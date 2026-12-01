import AppKit
import ApplicationServices

public struct PageText: Equatable, Sendable {
    public let text: String
    public let highlight: String?
    /// Where the app says the selection starts, in `Character` offsets, if it said.
    public let highlightHint: Int?

    public init(text: String, highlight: String?, highlightHint: Int?) {
        self.text = text; self.highlight = highlight; self.highlightHint = highlightHint
    }
}

public enum TextSourceError: Error, Equatable { case noAccessibility, nothing }

@MainActor
public protocol TextSourcing {
    func readPage() async throws -> PageText
}

public struct PageStart: Equatable, Sendable {
    public let sentence: Int
    public let onlyHighlight: Bool
    public let note: String?

    public init(sentence: Int, onlyHighlight: Bool, note: String?) {
        self.sentence = sentence; self.onlyHighlight = onlyHighlight; self.note = note
    }
}

public enum PageStarter {
    public static func start(page: PageText, plan: ReadingPlan, mode: ReadingHighlightMode) -> PageStart {
        guard let raw = page.highlight else {
            return PageStart(sentence: 0, onlyHighlight: false, note: nil)
        }
        let highlight = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !highlight.isEmpty else {
            return PageStart(sentence: 0, onlyHighlight: false, note: nil)
        }
        // The app's range starts where the raw highlight starts; the locator trims
        // the needle, so move the hint past the whitespace it trims.
        let leading = raw.prefix { $0.isWhitespace || $0.isNewline }.count
        let hint = page.highlightHint.map { $0 + leading }
        guard let match = HighlightLocator.locate(highlight, in: page.text, hint: hint),
              let sentence = plan.sentenceIndex(atOrAfter: match.offset) else {
            return PageStart(sentence: 0, onlyHighlight: true,
                             note: "Reading only your highlight. Rawi couldn’t find it on the page.")
        }
        return PageStart(sentence: sentence, onlyHighlight: mode == .only,
                         note: match.ambiguous
                            ? "That sentence appears more than once. Rawi started at the first."
                            : nil)
    }
}

/// When the select-all-and-copy fallback is allowed to touch the user's app.
enum ClipboardFallbackPolicy {
    static let textRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox", "AXWebArea", "AXDocument"]

    /// Only text-holding elements, never a password field, never Rawi itself.
    static func allows(role: String?, subrole: String?, isSelf: Bool) -> Bool {
        guard !isSelf, subrole != (kAXSecureTextFieldSubrole as String),
              let role, textRoles.contains(role) else { return false }
        return true
    }

    /// Press ⌘C for the highlight only when AX gave no selected text and the
    /// selected range, if AX reported one, is not empty. With no selection some
    /// editors (VS Code) copy the whole line.
    static func copiesHighlight(selectedText: String?, selectedRangeLength: Int?) -> Bool {
        if let selectedText, !selectedText.isEmpty { return false }
        if let selectedRangeLength { return selectedRangeLength > 0 }
        return true
    }

    /// Put the user's clipboard back only if the fallback actually changed it.
    static func needsRestore(startCount: Int, endCount: Int) -> Bool { startCount != endCount }
}

enum AXTextOffsets {
    /// AX counts UTF-16 units; the plan counts Characters. Nil when the location
    /// is outside the text (some apps report negative locations).
    static func characterOffset(inUTF16 text: String, location: Int) -> Int? {
        let utf16 = text.utf16
        guard location >= 0, location <= utf16.count else { return nil }
        let end = utf16.index(utf16.startIndex, offsetBy: location)
        return String(decoding: utf16[utf16.startIndex..<end], as: UTF16.self).count
    }
}

/// Polls `NSPasteboard.changeCount` instead of guessing how long a copy takes.
@MainActor
enum PasteboardWait {
    /// True as soon as the count moves away from `baseline`; false after `timeout`.
    /// The number of polls is fixed up front, so it always ends.
    static func change(from baseline: Int,
                       changeCount: () -> Int,
                       sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) },
                       interval: Duration = .milliseconds(20),
                       timeout: Duration = .seconds(1)) async -> Bool {
        let polls = interval > .zero ? max(1, Int((timeout / interval).rounded(.up))) : 1
        for poll in 0...polls {
            if changeCount() != baseline { return true }
            if poll < polls { await sleep(interval) }
        }
        return false
    }
}

/// Reads the front window's text.
///
/// Accessibility first: it asks the focused element for its text and its selected
/// range, touching nothing the user can see. Chromium and Electron build their
/// accessibility tree only when asked, so `AXManualAccessibility` is set first,
/// exactly as `SystemFocusProbe` does (and `AXEnhancedUserInterface` is not, for
/// the same window-manager reason). They build it asynchronously, so an empty
/// first read is retried once after a short wait.
///
/// When an app gives no text that way, and the focused element is a text area,
/// field, combo box, web area or document (never a password field, never Rawi
/// itself), it falls back to select-all and copy, with the clipboard stashed and
/// restored around it and the select-all collapsed to a caret afterwards.
///
/// This is the only reader that needs Accessibility: it throws `.noAccessibility`
/// without it. Text handed to Rawi through Services arrives as a string and must
/// not be routed through here, so Services keep working with Accessibility off.
@MainActor
public final class SystemTextSource: TextSourcing {
    public init() {}

    public func readPage() async throws -> PageText {
        guard AXIsProcessTrusted() else { throw TextSourceError.noAccessibility }
        guard let front = NSWorkspace.shared.frontmostApplication else { throw TextSourceError.nothing }
        let isSelf = front.processIdentifier == getpid()
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        var element = focusedElement(app)
        if let element, let page = readViaAccessibility(element) { return page }
        // Chromium and Electron build the tree after being asked; give them a moment.
        try? await Task.sleep(for: .milliseconds(100))
        element = focusedElement(app) ?? element
        guard let element else { throw TextSourceError.nothing }
        if let page = readViaAccessibility(element) { return page }

        guard ClipboardFallbackPolicy.allows(role: string(element, kAXRoleAttribute),
                                             subrole: string(element, kAXSubroleAttribute),
                                             isSelf: isSelf) else { throw TextSourceError.nothing }
        let selection = selectedRange(element)
        if let page = await readViaClipboard(selectedText: string(element, kAXSelectedTextAttribute),
                                             selectedRangeLength: selection?.length) {
            return page
        }
        throw TextSourceError.nothing
    }

    private func focusedElement(_ app: AXUIElement) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let element = ref as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.5)
        return element
    }

    private func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private func selectedRange(_ element: AXUIElement) -> CFRange? {
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef, CFGetTypeID(rangeRef) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(rangeRef as! AXValue, .cfRange, &range) ? range : nil
    }

    private func readViaAccessibility(_ element: AXUIElement) -> PageText? {
        // Never a password field, whatever else is true.
        if string(element, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) { return nil }
        guard let text = string(element, kAXValueAttribute), text.count > 1 else { return nil }
        let highlight = string(element, kAXSelectedTextAttribute)

        var hint: Int?
        if let range = selectedRange(element), range.length > 0 {
            hint = AXTextOffsets.characterOffset(inUTF16: text, location: range.location)
        }
        return PageText(text: text, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                        highlightHint: hint)
    }

    /// Select all, copy, put the clipboard back. Rawi already pastes with a
    /// synthesized ⌘V; this is the same trick the other way round.
    private func readViaClipboard(selectedText: String?, selectedRangeLength: Int?) async -> PageText? {
        let pb = NSPasteboard.general
        let stash = PasteboardStash.capture(pb)
        let startCount = pb.changeCount

        // The highlight first: from AX if it gave it, else copy it, but only when
        // there is a selection to copy.
        var highlight = (selectedText?.isEmpty ?? true) ? nil : selectedText
        if ClipboardFallbackPolicy.copiesHighlight(selectedText: selectedText,
                                                   selectedRangeLength: selectedRangeLength) {
            let before = pb.changeCount
            press(key: 8, flags: .maskCommand)                  // ⌘C
            if await PasteboardWait.change(from: before, changeCount: { pb.changeCount }) {
                highlight = pb.string(forType: .string)
            }
        }

        // Baseline only after the first copy settled or timed out.
        let beforeAll = pb.changeCount
        press(key: 0, flags: .maskCommand)                      // ⌘A
        press(key: 8, flags: .maskCommand)                      // ⌘C
        let copied = await PasteboardWait.change(from: beforeAll, changeCount: { pb.changeCount })
        let page = copied ? pb.string(forType: .string) : nil
        // Collapse the select-all to a caret so the next keystroke can't replace the document.
        press(key: 124, flags: [])                              // →
        // A copy that timed out may still land; let it land before the restore, not after.
        if !copied { try? await Task.sleep(for: .milliseconds(150)) }
        if ClipboardFallbackPolicy.needsRestore(startCount: startCount, endCount: pb.changeCount) {
            stash.restore(to: pb)
        }

        guard let page, !page.isEmpty else { return nil }
        // Select-all replaced the user's highlight; there is no cheap, safe way to
        // restore it, so the highlight is carried as text and located in the page.
        return PageText(text: page, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                        highlightHint: nil)
    }

    private func press(key code: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

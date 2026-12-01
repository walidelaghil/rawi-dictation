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
        guard let highlight = page.highlight?.trimmingCharacters(in: .whitespacesAndNewlines),
              !highlight.isEmpty else {
            return PageStart(sentence: 0, onlyHighlight: false, note: nil)
        }
        guard let match = HighlightLocator.locate(highlight, in: page.text, hint: page.highlightHint),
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

/// Reads the front window's text.
///
/// Accessibility first: it asks the focused element for its text and its selected
/// range, touching nothing the user can see. Chromium and Electron build their
/// accessibility tree only when asked, so `AXManualAccessibility` is set first,
/// exactly as `SystemFocusProbe` does (and `AXEnhancedUserInterface` is not, for
/// the same window-manager reason).
///
/// When an app gives no text that way, it falls back to select-all and copy, with
/// the clipboard stashed and restored around it.
@MainActor
public final class SystemTextSource: TextSourcing {
    public init() {}

    public func readPage() async throws -> PageText {
        guard AXIsProcessTrusted() else { throw TextSourceError.noAccessibility }
        guard let front = NSWorkspace.shared.frontmostApplication else { throw TextSourceError.nothing }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        if let page = readViaAccessibility(app) { return page }
        if let page = await readViaClipboard() { return page }
        throw TextSourceError.nothing
    }

    private func readViaAccessibility(_ app: AXUIElement) -> PageText? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let element = ref as! AXUIElement

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
              let text = value as? String, text.count > 1 else { return nil }

        var selected: CFTypeRef?
        let highlight = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected)
            == .success ? (selected as? String) : nil

        var hint: Int?
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeRef, CFGetTypeID(rangeRef) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(rangeRef as! AXValue, .cfRange, &range), range.length > 0 {
                // AX counts UTF-16 units; the plan counts Characters.
                let utf16 = Array(text.utf16)
                if range.location <= utf16.count {
                    let prefix = String(decoding: utf16[0..<range.location], as: UTF16.self)
                    hint = prefix.count
                }
            }
        }
        return PageText(text: text, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                        highlightHint: hint)
    }

    /// Select all, copy, put the clipboard back. Rawi already pastes with a
    /// synthesized ⌘V; this is the same trick the other way round.
    private func readViaClipboard() async -> PageText? {
        let pb = NSPasteboard.general
        let stash = PasteboardStash.capture(pb)
        defer { stash.restore(to: pb) }

        // The highlight first: copy what is selected, if anything.
        let before = pb.changeCount
        press(key: 8)                                   // ⌘C
        try? await Task.sleep(for: .milliseconds(120))
        let highlight = pb.changeCount != before ? pb.string(forType: .string) : nil

        let beforeAll = pb.changeCount
        press(key: 0)                                   // ⌘A
        press(key: 8)                                   // ⌘C
        try? await Task.sleep(for: .milliseconds(180))
        guard pb.changeCount != beforeAll, let page = pb.string(forType: .string),
              !page.isEmpty else { return nil }
        // Select-all replaced the user's highlight; there is no cheap, safe way to
        // restore it, so the highlight is carried as text and located in the page.
        return PageText(text: page, highlight: highlight, highlightHint: nil)
    }

    private func press(key code: CGKeyCode) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

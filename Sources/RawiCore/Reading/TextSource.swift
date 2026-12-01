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
    /// With "only itself", the last sentence the highlight reaches; nil reads to the end.
    public let last: Int?
    /// Set when the highlight is not on the page: read this text on its own
    /// instead of the page.
    public let highlightText: String?

    public init(sentence: Int, onlyHighlight: Bool, note: String?,
                last: Int? = nil, highlightText: String? = nil) {
        self.sentence = sentence; self.onlyHighlight = onlyHighlight; self.note = note
        self.last = last; self.highlightText = highlightText
    }
}

public enum PageStarter {
    public static let notFoundNote = "Reading only your highlight. Rawi couldn’t find it on the page."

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
            return PageStart(sentence: 0, onlyHighlight: true, note: notFoundNote, highlightText: highlight)
        }
        // "Only itself" reads every sentence the highlight touches, not just the first.
        let last = mode == .only
            ? max(sentence, plan.sentenceIndex(atOrAfter: max(match.end - 1, match.offset)) ?? sentence)
            : nil
        return PageStart(sentence: sentence, onlyHighlight: mode == .only,
                         note: match.ambiguous
                            ? "That sentence appears more than once. Rawi started at the first."
                            : nil,
                         last: last)
    }
}

/// When the select-all-and-copy fallback is allowed to touch the user's app.
enum ClipboardFallbackPolicy {
    static let controlRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
    static let pageRoles: Set<String> = ["AXWebArea", "AXDocument"]
    static let textRoles = controlRoles.union(pageRoles)

    /// Only text-holding elements, never a password field, never Rawi itself.
    static func allows(role: String?, subrole: String?, isSelf: Bool) -> Bool {
        guard !isSelf, subrole != (kAXSecureTextFieldSubrole as String),
              let role, textRoles.contains(role) else { return false }
        return true
    }

    /// Press ⌘C for the highlight only when AX gave no selected text and the
    /// selection is known to be non-empty. With no range at all only browsers'
    /// web areas and documents copy (they expose selection through text markers
    /// and ignore ⌘C on an empty one); a text control with no or an empty range
    /// never does, because some editors (VS Code) copy the whole line.
    static func copiesHighlight(selectedText: String?, selectedRangeLength: Int?, role: String?) -> Bool {
        if let selectedText, !selectedText.isEmpty { return false }
        if let selectedRangeLength { return selectedRangeLength > 0 }
        guard let role else { return false }
        return pageRoles.contains(role)
    }

    /// Press → after select-all only where it collapses a selection the next
    /// keystroke could replace: text controls, or an editable web area or
    /// document. A read-only page needs none, and canvas apps must not be nudged.
    static func collapsesSelection(role: String?, isEditable: Bool) -> Bool {
        guard let role else { return false }
        if controlRoles.contains(role) { return true }
        return pageRoles.contains(role) && isEditable
    }

    /// Keystrokes go to whichever app is in front, so before each one the app
    /// that passed the gate must still be in front, focused on a text element,
    /// and nothing else (a dictation about to paste) may be using the keyboard.
    static func stillTargeted(startPID: pid_t, currentPID: pid_t?, role: String?, subrole: String?,
                              canTouchKeyboard: Bool = true) -> Bool {
        guard canTouchKeyboard, currentPID == startPID else { return false }
        return allows(role: role, subrole: subrole, isSelf: false)
    }

    /// Put the user's clipboard back only if the fallback actually changed it.
    static func needsRestore(startCount: Int, endCount: Int) -> Bool { startCount != endCount }
}

/// What the focused element's `AXValue` says about falling back to the clipboard.
enum AXValueRead: Equatable {
    /// No value at all: the app doesn't expose its text, so the fallback may run.
    case missing
    /// A value that is empty or one character (an empty search box): nothing to read, no ⌘A.
    case tooShort
    case text(String)

    static func classify(_ value: String?) -> AXValueRead {
        guard let value else { return .missing }
        return value.count > 1 ? .text(value) : .tooShort
    }
}

/// After the restore, a copy that landed late would overwrite the user's clipboard.
enum LateCopyPolicy {
    /// Restore again only when the clipboard now holds what we copied, not
    /// something the user copied meanwhile.
    static func shouldRestoreAgain(currentString: String?, copiedStrings: [String]) -> Bool {
        guard let currentString else { return false }
        return copiedStrings.contains(currentString)
    }
}

/// What a copy that lands after the reader is done would look like, so the
/// watch can tell our own late copy from one the user made.
struct LateCopyExpectation: Equatable, Sendable {
    /// What our copies put on the clipboard.
    var copied: [String] = []
    /// ⌘C presses whose change was never seen: they may still land.
    var unseenCopies = 0
    /// Set when only the highlight copy is unseen: it would hold part of this page.
    var pageText: String?

    var needsWatch: Bool { !copied.isEmpty || unseenCopies > 0 }

    func isOurs(_ current: String?) -> Bool {
        // A page copy that never landed: we can't know its text, so the first
        // change is taken as ours. Losing the user's clipboard is the worse mistake.
        if unseenCopies > 0, pageText == nil { return true }
        if LateCopyPolicy.shouldRestoreAgain(currentString: current, copiedStrings: copied) { return true }
        if unseenCopies > 0, let pageText, let current, !current.isEmpty, pageText.contains(current) {
            return true
        }
        return false
    }
}

/// Runs after the reader has restored the clipboard, for about 3 s.
@MainActor
enum LateCopyWatch {
    static func run(_ expectation: LateCopyExpectation,
                    changeCount: () -> Int,
                    currentString: () -> String?,
                    sleep: (Duration) async -> Void = { await UncancellableSleep.sleep($0) },
                    interval: Duration = .milliseconds(100),
                    polls: Int = 30,
                    restore: () -> Void) async {
        guard expectation.needsWatch else { return }
        var remaining = max(expectation.unseenCopies, 1)
        var baseline = changeCount()
        for _ in 0..<polls {
            await sleep(interval)
            guard changeCount() != baseline else { continue }
            // The user copied something of their own: from now on it's theirs.
            guard expectation.isOurs(currentString()) else { return }
            restore()
            remaining -= 1
            if remaining == 0 { return }
            baseline = changeCount()
        }
    }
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

/// A sleep that a cancelled task cannot cut short. Once a keystroke has been
/// posted, the waits after it protect the user's clipboard and must run out.
@MainActor
enum UncancellableSleep {
    static func sleep(_ duration: Duration) async {
        let (seconds, attoseconds) = duration.components
        let interval = Double(seconds) + Double(attoseconds) / 1e18
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, interval)) { continuation.resume() }
        }
    }
}

/// Polls `NSPasteboard.changeCount` instead of guessing how long a copy takes.
@MainActor
enum PasteboardWait {
    /// True as soon as the count moves away from `baseline`; false after `timeout`.
    /// The number of polls is fixed up front, so it always ends, and the default
    /// sleep ignores cancellation, so it never ends early either.
    static func change(from baseline: Int,
                       changeCount: () -> Int,
                       sleep: (Duration) async -> Void = { await UncancellableSleep.sleep($0) },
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

/// The read hotkey (⌃⌥R) is still held when the fallback starts; synthesized
/// keys must not mix with it.
@MainActor
enum ModifierRelease {
    static let held: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    /// True once ⌃ ⌥ ⇧ ⌘ are all up; false if they are still down after `timeout`.
    static func wait(flags: () -> CGEventFlags,
                     sleep: (Duration) async -> Void = { await UncancellableSleep.sleep($0) },
                     interval: Duration = .milliseconds(20),
                     timeout: Duration = .milliseconds(500)) async -> Bool {
        let polls = interval > .zero ? max(1, Int((timeout / interval).rounded(.up))) : 1
        for poll in 0...polls {
            if flags().intersection(held).isEmpty { return true }
            if poll < polls { await sleep(interval) }
        }
        return false
    }
}

enum ClipboardKey: Equatable, CustomStringConvertible {
    case copy, selectAll, right
    var description: String {
        switch self {
        case .copy: "copy"
        case .selectAll: "selectAll"
        case .right: "right"
        }
    }
}

/// Select all, copy, put the clipboard back — with every outside effect injected,
/// so the order of keystrokes, checks, waits and restores can be tested without
/// touching a real app or pasteboard.
@MainActor
struct ClipboardReader {
    var isCancelled: () -> Bool
    /// True once the hotkey's modifiers are up; false if they are still held after the cap.
    var waitForModifiers: () async -> Bool
    var changeCount: () -> Int
    var currentString: () -> String?
    /// Captures the clipboard and returns the closure that puts it back.
    var stash: () -> () -> Void
    var press: (ClipboardKey) -> Void
    /// Same app still in front, focused element still passes the gate.
    var stillTargeted: () -> Bool
    /// Must not be cancellable: it runs after keys have been posted.
    var sleep: (Duration) async -> Void
    /// Watches for a copy that lands after the restore; gets what to expect and the restorer.
    var watchLateCopy: (_ expectation: LateCopyExpectation, _ restore: @escaping () -> Void) -> Void

    /// The highlight copy usually copies nothing (no selection on the page), so it
    /// gets a short wait; a long document can take seconds to copy.
    static let highlightTimeout: Duration = .milliseconds(300)
    static let pageTimeout: Duration = .seconds(3)

    func read(copiesHighlight: Bool, collapses: Bool, selectedText: String?) async -> PageText? {
        // Last moment a cancel can stop us cleanly: nothing posted, nothing to restore.
        guard !isCancelled() else { return nil }
        // ⌃⌥ still down would turn ⌘A into ⌃⌥⌘A; better not to read at all.
        guard await waitForModifiers(), !isCancelled() else { return nil }

        let restore = stash()
        let startCount = changeCount()
        var expectation = LateCopyExpectation()
        var posted = false

        // From here on, every exit puts the clipboard back if we moved it.
        func finish(_ result: PageText?) -> PageText? {
            if ClipboardFallbackPolicy.needsRestore(startCount: startCount, endCount: changeCount()) {
                restore()
            }
            if posted { watchLateCopy(expectation, restore) }
            return result
        }

        // The highlight first: from AX if it gave it, else copy it when there is one.
        var highlight = (selectedText?.isEmpty ?? true) ? nil : selectedText
        var highlightUnseen = false
        if copiesHighlight {
            guard stillTargeted() else { return finish(nil) }
            let before = changeCount()
            press(.copy); posted = true
            if await PasteboardWait.change(from: before, changeCount: changeCount, sleep: sleep,
                                           timeout: Self.highlightTimeout) {
                highlight = currentString()
                if let highlight { expectation.copied.append(highlight) }
            } else {
                highlightUnseen = true
            }
        }

        // Baseline only after the first copy settled or timed out.
        guard stillTargeted() else {
            if highlightUnseen { expectation.unseenCopies = 1 }
            return finish(nil)
        }
        let beforeAll = changeCount()
        press(.selectAll); posted = true
        press(.copy)
        let landed = await PasteboardWait.change(from: beforeAll, changeCount: changeCount, sleep: sleep,
                                                 timeout: Self.pageTimeout)
        if landed, highlightUnseen {
            // That change may have been the late highlight copy, not the page:
            // give the page a moment to land on top of it, and take the latest.
            if await PasteboardWait.change(from: changeCount(), changeCount: changeCount, sleep: sleep,
                                           timeout: Self.highlightTimeout) {
                highlightUnseen = false
            }
        }
        let page = landed ? currentString() : nil
        if let page { expectation.copied.append(page) }
        expectation.unseenCopies = (highlightUnseen ? 1 : 0) + (landed ? 0 : 1)
        if highlightUnseen, landed { expectation.pageText = page }

        // Collapse the select-all to a caret so the next keystroke can't replace
        // the document — but only into the app we checked.
        var aborted = false
        if collapses {
            if stillTargeted() { press(.right) } else { aborted = true }
        }
        // A copy that timed out may still land; let it land before the restore, not after.
        if !landed { await sleep(.milliseconds(150)) }
        guard !aborted, let page, !page.isEmpty else { return finish(nil) }
        // Select-all replaced the user's highlight; there is no cheap, safe way to
        // restore it, so the highlight is carried as text and located in the page.
        return finish(PageText(text: page, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                               highlightHint: nil))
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
/// When the focused element has no `AXValue` at all (a value that is merely
/// short, like an empty search box, is not a reason), and it is a text area,
/// field, combo box, web area or document (never a password field, never Rawi
/// itself), it falls back to select-all and copy: it waits for the hotkey's
/// modifiers to be released, re-checks before each keystroke that the same app
/// and a text element are still in front, stashes and restores the clipboard
/// (and restores it again if our own copy lands late), and collapses the
/// select-all with → only in editable text.
///
/// This is the only reader that needs Accessibility: it throws `.noAccessibility`
/// without it. Text handed to Rawi through Services arrives as a string and must
/// not be routed through here, so Services keep working with Accessibility off.
@MainActor
public final class SystemTextSource: TextSourcing {
    /// False while something else owns the keyboard (a dictation about to paste):
    /// the fallback then stops before its next keystroke.
    private let canTouchKeyboard: @MainActor () -> Bool

    public init(canTouchKeyboard: @escaping @MainActor () -> Bool = { true }) {
        self.canTouchKeyboard = canTouchKeyboard
    }

    public func readPage() async throws -> PageText {
        guard AXIsProcessTrusted() else { throw TextSourceError.noAccessibility }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != getpid() else { throw TextSourceError.nothing }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        var element = focusedElement(app)
        if let element, case .page(let page) = readViaAccessibility(element) { return page }
        // Chromium and Electron build the tree after being asked; give them a moment.
        try? await Task.sleep(for: .milliseconds(100))
        element = focusedElement(app) ?? element
        guard let element else { throw TextSourceError.nothing }
        switch readViaAccessibility(element) {
        case .page(let page): return page
        case .nothing: throw TextSourceError.nothing
        case .noValue: break
        }

        let role = string(element, kAXRoleAttribute)
        guard ClipboardFallbackPolicy.allows(role: role, subrole: string(element, kAXSubroleAttribute),
                                             isSelf: false) else { throw TextSourceError.nothing }
        let selectedText = string(element, kAXSelectedTextAttribute)
        let copiesHighlight = ClipboardFallbackPolicy.copiesHighlight(
            selectedText: selectedText, selectedRangeLength: selectedRange(element)?.length, role: role)
        let collapses = ClipboardFallbackPolicy.collapsesSelection(role: role, isEditable: isEditable(element))
        if let page = await clipboardReader(pid: pid, app: app)
            .read(copiesHighlight: copiesHighlight, collapses: collapses, selectedText: selectedText) {
            return page
        }
        throw TextSourceError.nothing
    }

    private func clipboardReader(pid: pid_t, app: AXUIElement) -> ClipboardReader {
        let pb = NSPasteboard.general
        return ClipboardReader(
            isCancelled: { Task.isCancelled },
            waitForModifiers: {
                await ModifierRelease.wait(flags: { CGEventSource.flagsState(.combinedSessionState) })
            },
            changeCount: { pb.changeCount },
            currentString: { pb.string(forType: .string) },
            stash: {
                let stash = PasteboardStash.capture(pb)
                return { stash.restore(to: pb) }
            },
            press: { [weak self] key in
                switch key {
                case .copy: self?.press(key: 8, flags: .maskCommand)        // ⌘C
                case .selectAll: self?.press(key: 0, flags: .maskCommand)   // ⌘A
                case .right: self?.press(key: 124, flags: [])               // →
                }
            },
            stillTargeted: { [weak self] in
                guard let self else { return false }
                let focused = self.focusedElement(app)
                return ClipboardFallbackPolicy.stillTargeted(
                    startPID: pid,
                    currentPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                    role: focused.flatMap { self.string($0, kAXRoleAttribute) },
                    subrole: focused.flatMap { self.string($0, kAXSubroleAttribute) },
                    canTouchKeyboard: self.canTouchKeyboard())
            },
            sleep: { await UncancellableSleep.sleep($0) },
            watchLateCopy: { expectation, restore in
                guard expectation.needsWatch else { return }
                // An unstructured task: the reader's cancellation does not reach it.
                Task { @MainActor in
                    await LateCopyWatch.run(expectation,
                                            changeCount: { pb.changeCount },
                                            currentString: { pb.string(forType: .string) },
                                            restore: restore)
                }
            })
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

    /// Settable value, or (Chromium) an editable ancestor such as a contenteditable.
    private func isEditable(_ element: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
           settable.boolValue { return true }
        var ancestor: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, "AXEditableAncestor" as CFString, &ancestor) == .success
            && ancestor != nil
    }

    private enum AXRead { case page(PageText), noValue, nothing }

    private func readViaAccessibility(_ element: AXUIElement) -> AXRead {
        // Never a password field, whatever else is true.
        if string(element, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String) { return .nothing }
        let text: String
        switch AXValueRead.classify(string(element, kAXValueAttribute)) {
        case .missing: return .noValue
        case .tooShort: return .nothing
        case .text(let value): text = value
        }
        let highlight = string(element, kAXSelectedTextAttribute)

        var hint: Int?
        if let range = selectedRange(element), range.length > 0 {
            hint = AXTextOffsets.characterOffset(inUTF16: text, location: range.location)
        }
        return .page(PageText(text: text, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                              highlightHint: hint))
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

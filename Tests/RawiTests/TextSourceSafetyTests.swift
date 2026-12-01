import CoreGraphics
import Foundation
import Testing
@testable import RawiCore

@Suite("When the clipboard fallback may run") struct ClipboardFallbackPolicyTests {
    @Test("text roles are allowed", arguments: ["AXTextArea", "AXTextField", "AXComboBox", "AXWebArea", "AXDocument"])
    func allowed(role: String) {
        #expect(ClipboardFallbackPolicy.allows(role: role, subrole: nil, isSelf: false))
    }

    @Test("anything else is refused", arguments: ["AXList", "AXOutline", "AXGroup", "AXScrollArea"])
    func refused(role: String) {
        #expect(!ClipboardFallbackPolicy.allows(role: role, subrole: nil, isSelf: false))
    }

    @Test("no role is refused") func noRole() {
        #expect(!ClipboardFallbackPolicy.allows(role: nil, subrole: nil, isSelf: false))
    }

    @Test("a password field is refused even as a text field") func secure() {
        #expect(!ClipboardFallbackPolicy.allows(role: "AXTextField", subrole: "AXSecureTextField", isSelf: false))
    }

    @Test("Rawi itself is refused") func selfApp() {
        #expect(!ClipboardFallbackPolicy.allows(role: "AXTextArea", subrole: nil, isSelf: true))
    }

    @Test("copy the highlight only when AX had no text but saw a selection") func copiesHighlight() {
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: 5, role: "AXTextArea"))
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: "", selectedRangeLength: 5, role: "AXTextArea"))
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: 0, role: "AXWebArea"))
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: "Beta", selectedRangeLength: 4, role: "AXTextArea"))
    }

    @Test("with no range, browsers' web areas and documents still copy", arguments: ["AXWebArea", "AXDocument"])
    func noRangeWeb(role: String) {
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: nil, role: role))
    }

    @Test("with no range or an empty one, text controls never copy",
          arguments: ["AXTextArea", "AXTextField", "AXComboBox"])
    func noRangeControls(role: String) {
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: nil, role: role))
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: 0, role: role))
    }

    @Test("editable text controls get the collapsing arrow", arguments: ["AXTextArea", "AXTextField", "AXComboBox"])
    func collapsesControls(role: String) {
        #expect(ClipboardFallbackPolicy.collapsesSelection(role: role, isEditable: false))
    }

    @Test("web areas and documents get the arrow only when editable", arguments: ["AXWebArea", "AXDocument"])
    func collapsesWeb(role: String) {
        #expect(ClipboardFallbackPolicy.collapsesSelection(role: role, isEditable: true))
        #expect(!ClipboardFallbackPolicy.collapsesSelection(role: role, isEditable: false))
    }

    @Test("no role, no arrow") func collapsesNoRole() {
        #expect(!ClipboardFallbackPolicy.collapsesSelection(role: nil, isEditable: true))
    }

    @Test("still targeted only while the same app is in front with a text element") func stillTargeted() {
        #expect(ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 42, role: "AXTextArea", subrole: nil))
        #expect(!ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 43, role: "AXTextArea", subrole: nil))
        #expect(!ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: nil, role: "AXTextArea", subrole: nil))
        #expect(!ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 42, role: "AXList", subrole: nil))
        #expect(!ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 42, role: "AXTextField",
                                                       subrole: "AXSecureTextField"))
    }

    @Test("fall back only when there is no AXValue at all") func valueOutcome() {
        #expect(AXValueRead.classify(nil) == .missing)
        #expect(AXValueRead.classify("") == .tooShort)
        #expect(AXValueRead.classify("a") == .tooShort)
        #expect(AXValueRead.classify("ab") == .text("ab"))
    }

    @Test("restore only when the clipboard moved") func restore() {
        #expect(!ClipboardFallbackPolicy.needsRestore(startCount: 7, endCount: 7))
        #expect(ClipboardFallbackPolicy.needsRestore(startCount: 7, endCount: 9))
    }
}

@Suite("UTF-16 range locations to Characters") struct CharacterOffsetTests {
    @Test("a negative location is refused") func negative() {
        #expect(AXTextOffsets.characterOffset(inUTF16: "abc", location: -1) == nil)
    }

    @Test("a location beyond the end is refused") func beyondEnd() {
        #expect(AXTextOffsets.characterOffset(inUTF16: "abc", location: 4) == nil)
    }

    @Test("the end itself is fine") func atEnd() {
        #expect(AXTextOffsets.characterOffset(inUTF16: "abc", location: 3) == 3)
    }

    @Test("Arabic with harakat counts each letter and its marks as one") func arabic() {
        let text = "مَرْحَبًا بِكَ"
        let target = text.range(of: "بِكَ")!
        let location = NSRange(target, in: text).location
        let expected = text.distance(from: text.startIndex, to: target.lowerBound)
        #expect(AXTextOffsets.characterOffset(inUTF16: text, location: location) == expected)
        #expect(expected < location)
    }

    @Test("an emoji is one Character but two UTF-16 units") func emoji() {
        #expect(AXTextOffsets.characterOffset(inUTF16: "😀ab", location: 2) == 1)
    }
}

@MainActor
@Suite("Waiting for the clipboard to change") struct PasteboardWaitTests {
    @Test("returns as soon as the count changes") func changes() async {
        var polls = 0
        var sleeps = 0
        let changed = await PasteboardWait.change(
            from: 10,
            changeCount: { polls += 1; return polls >= 3 ? 11 : 10 },
            sleep: { _ in sleeps += 1 })
        #expect(changed)
        #expect(polls == 3)
        #expect(sleeps == 2)
    }

    @Test("times out when nothing changes") func timesOut() async {
        var sleeps = 0
        let changed = await PasteboardWait.change(
            from: 10, changeCount: { 10 }, sleep: { _ in sleeps += 1 },
            interval: .milliseconds(20), timeout: .seconds(1))
        #expect(!changed)
        #expect(sleeps == 50)
    }

    @Test("never loops forever, even with a zero interval") func bounded() async {
        var sleeps = 0
        let changed = await PasteboardWait.change(
            from: 10, changeCount: { 10 }, sleep: { _ in sleeps += 1 },
            interval: .zero, timeout: .seconds(1))
        #expect(!changed)
        #expect(sleeps <= 1)
    }
}

@Suite("Restoring again after a late copy") struct LateCopyPolicyTests {
    @Test("our own late copy is undone") func ours() {
        #expect(LateCopyPolicy.shouldRestoreAgain(currentString: "page", copiedStrings: ["page", "hi"]))
        #expect(LateCopyPolicy.shouldRestoreAgain(currentString: "hi", copiedStrings: ["page", "hi"]))
    }

    @Test("the user's own copy is left alone") func theirs() {
        #expect(!LateCopyPolicy.shouldRestoreAgain(currentString: "mine", copiedStrings: ["page"]))
        #expect(!LateCopyPolicy.shouldRestoreAgain(currentString: nil, copiedStrings: ["page"]))
        #expect(!LateCopyPolicy.shouldRestoreAgain(currentString: "page", copiedStrings: []))
    }
}

@MainActor
@Suite("Sleeping through cancellation") struct UncancellableSleepTests {
    @Test("a cancelled task still sleeps the whole time") func cancelled() async {
        let task = Task { @MainActor () -> Duration in
            let clock = ContinuousClock()
            let start = clock.now
            await UncancellableSleep.sleep(.milliseconds(60))
            return clock.now - start
        }
        task.cancel()
        let elapsed = await task.value
        #expect(elapsed >= .milliseconds(50))
    }

    @Test("the default clipboard wait does not end early in a cancelled task") func waitCancelled() async {
        let task = Task { @MainActor () -> Duration in
            let clock = ContinuousClock()
            let start = clock.now
            _ = await PasteboardWait.change(from: 1, changeCount: { 1 },
                                            interval: .milliseconds(10), timeout: .milliseconds(60))
            return clock.now - start
        }
        task.cancel()
        let elapsed = await task.value
        #expect(elapsed >= .milliseconds(50))
    }

    @Test("an injected sleep is still driven to the end in a cancelled task") func injected() async {
        let task = Task { @MainActor () -> Int in
            var sleeps = 0
            _ = await PasteboardWait.change(from: 1, changeCount: { 1 }, sleep: { _ in sleeps += 1 },
                                            interval: .milliseconds(20), timeout: .seconds(1))
            return sleeps
        }
        task.cancel()
        #expect(await task.value == 50)
    }
}

@MainActor
@Suite("Waiting for the hotkey's modifiers to be let go") struct ModifierReleaseTests {
    @Test("nothing held, no wait") func released() async {
        var sleeps = 0
        let ok = await ModifierRelease.wait(flags: { [] }, sleep: { _ in sleeps += 1 })
        #expect(ok)
        #expect(sleeps == 0)
    }

    @Test("waits while ⌃⌥ are held, then goes") func held() async {
        var polls = 0
        var sleeps = 0
        let ok = await ModifierRelease.wait(
            flags: { polls += 1; return polls < 4 ? [.maskControl, .maskAlternate] : [] },
            sleep: { _ in sleeps += 1 })
        #expect(ok)
        #expect(sleeps == 3)
    }

    @Test("caps lock and other flags don't count") func otherFlags() async {
        let ok = await ModifierRelease.wait(flags: { [.maskAlphaShift, .maskNumericPad] }, sleep: { _ in })
        #expect(ok)
    }

    @Test("gives up after about 500 ms", arguments: [CGEventFlags.maskShift, .maskCommand])
    func capped(flag: CGEventFlags) async {
        var sleeps = 0
        let ok = await ModifierRelease.wait(flags: { flag }, sleep: { _ in sleeps += 1 },
                                            interval: .milliseconds(20), timeout: .milliseconds(500))
        #expect(!ok)
        #expect(sleeps == 25)
    }
}

/// A pretend app and clipboard: no keystrokes, no real pasteboard, no AX.
@MainActor
final class FakeDesk {
    var count = 10
    var clip: String? = "user's"
    var log: [String] = []
    var posted: [ClipboardKey] = []
    var restores = 0
    var targeted = true
    var cancelled = false
    var modifiersReleased = true
    var highlight: String? = "Beta"
    var page: String? = "Alpha. Beta."
    var copyLands = true
    /// Per ⌘C, in order: lands after this many sleeps (0 = at once), nil = never.
    /// Empty means `copyLands` decides for every copy.
    var copyDelays: [Int?] = []
    var sleeps: [Duration] = []
    var lateWatch: LateCopyExpectation?
    var onPress: ((ClipboardKey) -> Void)?
    private var selectedAll = false
    private var copies = 0
    private var inFlight: [(at: Int, value: String?)] = []

    private func land(_ value: String?) { count += 1; clip = value }

    func reader() -> ClipboardReader {
        ClipboardReader(
            isCancelled: { self.cancelled },
            waitForModifiers: { self.log.append("modifiers"); return self.modifiersReleased },
            changeCount: { self.count },
            currentString: { self.clip },
            stash: {
                let saved = self.clip
                return { self.restores += 1; self.clip = saved; self.count += 1 }
            },
            press: { key in
                self.log.append("\(key)")
                self.posted.append(key)
                switch key {
                case .selectAll: self.selectedAll = true
                case .copy:
                    let delay: Int? = self.copies < self.copyDelays.count
                        ? self.copyDelays[self.copies] : (self.copyLands ? 0 : nil)
                    self.copies += 1
                    let value = self.selectedAll ? self.page : self.highlight
                    if delay == 0 { self.land(value) }
                    else if let delay { self.inFlight.append((self.sleeps.count + delay, value)) }
                case .right: self.selectedAll = false
                }
                self.onPress?(key)
            },
            stillTargeted: { self.targeted },
            sleep: {
                self.sleeps.append($0)
                let due = self.inFlight.filter { $0.at <= self.sleeps.count }
                self.inFlight.removeAll { $0.at <= self.sleeps.count }
                for copy in due { self.land(copy.value) }
            },
            watchLateCopy: { expectation, _ in self.lateWatch = expectation })
    }
}

@MainActor
@Suite("Reading through the clipboard") struct ClipboardReaderTests {
    @Test("select all, copy, collapse, then put the clipboard back") func happy() async {
        let desk = FakeDesk()
        let page = await desk.reader().read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(page == PageText(text: "Alpha. Beta.", highlight: nil, highlightHint: nil))
        #expect(desk.log == ["modifiers", "selectAll", "copy", "right"])
        #expect(desk.restores == 1)
        #expect(desk.clip == "user's")
        #expect(desk.lateWatch == LateCopyExpectation(copied: ["Alpha. Beta."]))
    }

    @Test("the highlight is copied first when asked") func highlight() async {
        let desk = FakeDesk()
        let page = await desk.reader().read(copiesHighlight: true, collapses: true, selectedText: nil)
        #expect(page?.highlight == "Beta")
        #expect(desk.posted == [.copy, .selectAll, .copy, .right])
        #expect(desk.lateWatch.map { Set($0.copied) } == Set(["Alpha. Beta.", "Beta"]))
        #expect(desk.lateWatch?.unseenCopies == 0)
    }

    @Test("a read-only page gets no arrow key") func noCollapse() async {
        let desk = FakeDesk()
        _ = await desk.reader().read(copiesHighlight: false, collapses: false, selectedText: nil)
        #expect(desk.posted == [.selectAll, .copy])
        #expect(desk.restores == 1)
    }

    @Test("cancelled before the first key: nothing posted, nothing restored") func cancelledEarly() async {
        let desk = FakeDesk()
        desk.cancelled = true
        let page = await desk.reader().read(copiesHighlight: true, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted.isEmpty)
        #expect(desk.restores == 0)
        #expect(desk.lateWatch == nil)
    }

    @Test("cancelled after a key: the waits and the grace still run to the end") func cancelledLate() async {
        let desk = FakeDesk()
        desk.copyLands = false
        desk.onPress = { _ in desk.cancelled = true }
        _ = await desk.reader().read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(desk.posted == [.selectAll, .copy, .right])
        // The page copy now gets 3 s (150 polls of 20 ms) before it counts as timed out.
        #expect(desk.sleeps.filter { $0 == .milliseconds(20) }.count == 150)
        #expect(desk.sleeps.last == .milliseconds(150))
        #expect(desk.clip == "user's")
    }

    @Test("another app came to the front before ⌘A: nothing posted") func lostBeforeSelectAll() async {
        let desk = FakeDesk()
        desk.targeted = false
        let page = await desk.reader().read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted.isEmpty)
        #expect(desk.restores == 0)
    }

    @Test("lost the app after the highlight copy: stop, put the clipboard back") func lostAfterHighlight() async {
        let desk = FakeDesk()
        desk.onPress = { _ in desk.targeted = false }
        let page = await desk.reader().read(copiesHighlight: true, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted == [.copy])
        #expect(desk.restores == 1)
        #expect(desk.clip == "user's")
    }

    @Test("lost the app before the arrow: no arrow, clipboard back") func lostBeforeArrow() async {
        let desk = FakeDesk()
        desk.onPress = { key in if key == .copy { desk.targeted = false } }
        let page = await desk.reader().read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted == [.selectAll, .copy])
        #expect(desk.restores == 1)
        #expect(desk.clip == "user's")
    }

    // MARK: - Slow copies (Word, Pages, long documents)

    @Test("the highlight copy gets 300 ms and the page copy 3 s") func timeouts() async {
        let desk = FakeDesk()
        desk.copyLands = false
        _ = await desk.reader().read(copiesHighlight: true, collapses: false, selectedText: nil)
        #expect(desk.sleeps.filter { $0 == .milliseconds(20) }.count == 15 + 150)
    }

    @Test("a page copy slower than the wait is still watched, and undone when it lands") func slowPageCopy() async throws {
        let desk = FakeDesk()
        desk.copyLands = false
        let page = await desk.reader().read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.restores == 0)
        let watch = try #require(desk.lateWatch)
        #expect(watch.unseenCopies == 1)
        // Whatever lands first is ours: the user's clipboard comes back.
        #expect(watch.isOurs("Alpha. Beta."))
        #expect(watch.isOurs("anything at all"))
    }

    @Test("a late highlight copy landing in the page wait is not taken for the page") func lateHighlight() async {
        let desk = FakeDesk()
        // The highlight copy lands 5 polls into the page wait; the page copy 10 polls after ⌘A.
        desk.copyDelays = [20, 10]
        let page = await desk.reader().read(copiesHighlight: true, collapses: false, selectedText: nil)
        #expect(page?.text == "Alpha. Beta.")
        #expect(desk.clip == "user's")
        #expect(desk.lateWatch?.unseenCopies == 0)
    }

    @Test("a highlight copy still out after the page landed is watched as part of the page") func highlightStillOut() async throws {
        let desk = FakeDesk()
        desk.copyDelays = [nil, 0]
        let page = await desk.reader().read(copiesHighlight: true, collapses: false, selectedText: nil)
        #expect(page?.text == "Alpha. Beta.")
        let watch = try #require(desk.lateWatch)
        #expect(watch.unseenCopies == 1)
        #expect(watch.isOurs("Beta"))
        #expect(!watch.isOurs("the user's own copy"))
    }

    // MARK: - Held modifiers and cancellation

    @Test("modifiers still held after the cap: nothing is posted") func modifiersHeld() async {
        let desk = FakeDesk()
        desk.modifiersReleased = false
        let page = await desk.reader().read(copiesHighlight: true, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted.isEmpty)
        #expect(desk.restores == 0)
        #expect(desk.lateWatch == nil)
    }

    @Test("cancelled while waiting for the modifiers: nothing is posted") func cancelledDuringModifiers() async {
        let desk = FakeDesk()
        let reader = desk.reader()
        var r = reader
        r.waitForModifiers = { desk.cancelled = true; return true }
        let page = await r.read(copiesHighlight: false, collapses: true, selectedText: nil)
        #expect(page == nil)
        #expect(desk.posted.isEmpty)
    }
}

@MainActor
@Suite("Watching for a copy that lands late") struct LateCopyWatchTests {
    final class Board {
        var count = 0
        var clip: String? = "user's"
        var restores = 0
        var script: [Int: String] = [:]
        var polls = 0
    }

    func run(_ expectation: LateCopyExpectation, _ board: Board) async {
        await LateCopyWatch.run(
            expectation,
            changeCount: { board.count },
            currentString: { board.clip },
            sleep: { _ in
                board.polls += 1
                if let value = board.script[board.polls] { board.count += 1; board.clip = value }
            },
            restore: { board.restores += 1; board.clip = "user's"; board.count += 1 })
    }

    @Test("an unseen page copy is undone on the first change") func unseen() async {
        let board = Board(); board.script = [12: "Whole document"]
        await run(LateCopyExpectation(unseenCopies: 1), board)
        #expect(board.restores == 1)
        #expect(board.clip == "user's")
    }

    @Test("two unseen copies are both undone") func twoUnseen() async {
        let board = Board(); board.script = [3: "Beta", 9: "Whole document"]
        await run(LateCopyExpectation(unseenCopies: 2), board)
        #expect(board.restores == 2)
        #expect(board.clip == "user's")
    }

    @Test("the user's own copy after ours is left alone") func usersCopy() async {
        let board = Board(); board.script = [5: "Mine"]
        await run(LateCopyExpectation(copied: ["Alpha."], unseenCopies: 1, pageText: "Alpha. Beta."), board)
        #expect(board.restores == 0)
        #expect(board.clip == "Mine")
    }

    @Test("the watch ends after about 3 s") func ends() async {
        let board = Board()
        await run(LateCopyExpectation(unseenCopies: 1), board)
        #expect(board.polls == 30)
        #expect(board.restores == 0)
    }
}

@Suite("The keyboard is ours to touch") struct KeyboardOwnershipTests {
    @Test("dictation busy: no keystrokes, even in the right app") func dictationBusy() {
        #expect(!ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 42, role: "AXTextArea",
                                                       subrole: nil, canTouchKeyboard: false))
        #expect(ClipboardFallbackPolicy.stillTargeted(startPID: 42, currentPID: 42, role: "AXTextArea",
                                                      subrole: nil, canTouchKeyboard: true))
    }
}


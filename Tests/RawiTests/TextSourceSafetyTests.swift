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
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: 5))
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: "", selectedRangeLength: 5))
        #expect(ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: nil))
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: nil, selectedRangeLength: 0))
        #expect(!ClipboardFallbackPolicy.copiesHighlight(selectedText: "Beta", selectedRangeLength: 4))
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

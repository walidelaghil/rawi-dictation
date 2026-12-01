import Testing
@testable import RawiCore

@Suite("Highlight locator") struct HighlightLocatorTests {
    let page = "Intro line. Repeat me. Middle part. Repeat me. End."

    @Test("a unique highlight is found") func unique() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 23, end: 35, ambiguous: false))
    }

    @Test("a repeated highlight with no hint takes the first and says so") func repeatedNoHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 12, end: 22, ambiguous: true))
    }

    @Test("the position the app reports settles a repeat") func repeatedHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: 36)
        #expect(m == HighlightMatch(offset: 36, end: 46, ambiguous: false))
    }

    @Test("a hint that does not point at the text is ignored") func badHint() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: 2)
        #expect(m == HighlightMatch(offset: 23, end: 35, ambiguous: false))
    }

    @Test("surrounding whitespace in the highlight is ignored") func trims() {
        let m = HighlightLocator.locate("  Middle part.\n", in: page, hint: nil)
        #expect(m?.offset == 23)
    }

    @Test("a highlight that is not on the page is nil") func missing() {
        #expect(HighlightLocator.locate("Nowhere", in: page, hint: nil) == nil)
        #expect(HighlightLocator.locate("   ", in: page, hint: nil) == nil)
    }

    // MARK: - Whitespace differences between the highlight and the page

    @Test("a non-breaking space on the page matches a plain space") func nbsp() {
        let m = HighlightLocator.locate("Hello world.", in: "Say Hello\u{00A0}world. Bye.", hint: nil)
        #expect(m == HighlightMatch(offset: 4, end: 16, ambiguous: false))
    }

    @Test("a line break or double space on the page matches one space") func collapsed() {
        let page = "Alpha one.\nBeta  two. Gamma."
        let m = HighlightLocator.locate("one. Beta two.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 6, end: 21, ambiguous: false))
    }

    @Test("a hint still settles a repeat after whitespace is collapsed") func hintAfterCollapse() {
        let page = "Go  on. Wait. Go on."
        let m = HighlightLocator.locate("Go on.", in: page, hint: 14)
        #expect(m == HighlightMatch(offset: 14, end: 20, ambiguous: false))
    }

    // MARK: - Arabic

    @Test("Arabic with harakat is found at its Character offset") func arabicHarakat() {
        let page = "قَالَ الْمُعَلِّمُ: اقْرَأْ. ثُمَّ سَكَتَ."
        let needle = "ثُمَّ سَكَتَ."
        let m = HighlightLocator.locate(needle, in: page, hint: nil)
        let expected = page.distance(from: page.startIndex, to: page.range(of: needle)!.lowerBound)
        #expect(m == HighlightMatch(offset: expected, end: expected + needle.count, ambiguous: false))
    }

    @Test("Arabic without harakat does not match the same words with them") func arabicExact() {
        #expect(HighlightLocator.locate("ثم سكت.", in: "قال: ثُمَّ سَكَتَ.", hint: nil) == nil)
    }

    @Test("a mixed-direction highlight is found where it was written") func mixedDirection() {
        let page = "Open Rawi ثم اضغط Read. Done."
        let m = HighlightLocator.locate("ثم اضغط Read.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 10, end: 23, ambiguous: false))
    }
}


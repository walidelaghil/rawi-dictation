import Testing
@testable import RawiCore

@Suite("Highlight locator") struct HighlightLocatorTests {
    let page = "Intro line. Repeat me. Middle part. Repeat me. End."

    @Test("a unique highlight is found") func unique() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 23, ambiguous: false))
    }

    @Test("a repeated highlight with no hint takes the first and says so") func repeatedNoHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 12, ambiguous: true))
    }

    @Test("the position the app reports settles a repeat") func repeatedHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: 36)
        #expect(m == HighlightMatch(offset: 36, ambiguous: false))
    }

    @Test("a hint that does not point at the text is ignored") func badHint() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: 2)
        #expect(m == HighlightMatch(offset: 23, ambiguous: false))
    }

    @Test("surrounding whitespace in the highlight is ignored") func trims() {
        let m = HighlightLocator.locate("  Middle part.\n", in: page, hint: nil)
        #expect(m?.offset == 23)
    }

    @Test("a highlight that is not on the page is nil") func missing() {
        #expect(HighlightLocator.locate("Nowhere", in: page, hint: nil) == nil)
        #expect(HighlightLocator.locate("   ", in: page, hint: nil) == nil)
    }
}

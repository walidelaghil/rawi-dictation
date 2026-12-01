import Testing
@testable import RawiCore

@Suite("Where a read starts") struct PageStartTests {
    func start(_ highlight: String?, mode: ReadingHighlightMode = .toEnd, hint: Int? = nil,
               text: String = "Alpha one. Beta two. Gamma three.") -> PageStart {
        let page = PageText(text: text, highlight: highlight, highlightHint: hint)
        return PageStarter.start(page: page, plan: ReadingPlan.make(text: text), mode: mode)
    }

    @Test("no highlight reads from the top") func top() {
        #expect(start(nil) == PageStart(sentence: 0, onlyHighlight: false, note: nil))
    }

    @Test("a highlight starts there and reads on") func fromHighlight() {
        #expect(start("Beta two.") == PageStart(sentence: 1, onlyHighlight: false, note: nil))
    }

    @Test("a mid-sentence highlight starts at the sentence it is in") func midSentence() {
        #expect(start("two.").sentence == 1)
    }

    @Test("'only itself' reads just the highlight") func only() {
        #expect(start("Beta two.", mode: .only).onlyHighlight)
    }

    @Test("a highlight Rawi cannot find on the page is read on its own, and says so") func missing() {
        let s = PageStarter.start(page: PageText(text: "Alpha one.", highlight: "Elsewhere text.", highlightHint: nil),
                                  plan: ReadingPlan.make(text: "Alpha one."), mode: .toEnd)
        #expect(s.onlyHighlight)
        #expect(s.note == "Reading only your highlight. Rawi couldn’t find it on the page.")
        // The highlight itself is what gets read, not the page's first sentence.
        #expect(s.highlightText == "Elsewhere text.")
    }

    @Test("'only itself' covers every sentence the highlight spans") func onlySpan() {
        let s = start("Beta two. Gamma", mode: .only)
        #expect(s.sentence == 1)
        #expect(s.last == 2)
        #expect(s.highlightText == nil)
    }

    @Test("'only itself' on one sentence ends at that sentence") func onlyOne() {
        let s = start("Beta two.", mode: .only)
        #expect(s.sentence == 1)
        #expect(s.last == 1)
    }

    @Test("reading on from a highlight has no end") func toEndNoLast() {
        #expect(start("Beta two. Gamma").last == nil)
    }

    @Test("a highlight whose spaces differ from the page is still found") func nbspPage() {
        let text = "Alpha one. Beta\u{00A0}two. Gamma three."
        let s = PageStarter.start(page: PageText(text: text, highlight: "Beta two.", highlightHint: nil),
                                  plan: ReadingPlan.make(text: text), mode: .toEnd)
        #expect(s == PageStart(sentence: 1, onlyHighlight: false, note: nil))
    }

    @Test("a repeated sentence says which one Rawi took") func ambiguous() {
        let s = start("Same.", text: "Same. Other. Same.")
        #expect(s.sentence == 0)
        #expect(s.note == "That sentence appears more than once. Rawi started at the first.")
    }

    @Test("a hint picks the second of two identical sentences") func hintSecond() {
        let s = start("Same.", hint: 13, text: "Same. Other. Same.")
        #expect(s == PageStart(sentence: 2, onlyHighlight: false, note: nil))
    }

    @Test("a highlight with leading whitespace still lands on the hinted sentence") func hintLeadingSpace() {
        // The app's range starts at the space before the second "Same."
        let s = start(" Same.", hint: 12, text: "Same. Other. Same.")
        #expect(s == PageStart(sentence: 2, onlyHighlight: false, note: nil))
    }

    @Test("a highlight with a leading newline still lands on the hinted sentence") func hintLeadingNewline() {
        let s = start("\n Same.", hint: 12, text: "Same. Other.\n Same.")
        #expect(s == PageStart(sentence: 2, onlyHighlight: false, note: nil))
    }
}

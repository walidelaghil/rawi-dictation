import Testing
@testable import RawiCore

@Suite("Reading plan") struct ReadingPlanTests {
    @Test("splits English sentences and trims them") func english() {
        let plan = ReadingPlan.make(text: "First one. Second one!  Third one?")
        #expect(plan.sentences.map(\.text) == ["First one.", "Second one!", "Third one?"])
        #expect(plan.language == .english)
    }

    @Test("a decimal or an abbreviation-style dot is not a sentence end") func decimals() {
        let plan = ReadingPlan.make(text: "Pi is 3.14 today. Next.")
        #expect(plan.sentences.map(\.text) == ["Pi is 3.14 today.", "Next."])
    }

    @Test("newlines end a sentence and start a paragraph") func paragraphs() {
        let plan = ReadingPlan.make(text: "One. Two.\n\nThree.\nFour.")
        #expect(plan.sentences.map(\.paragraph) == [0, 0, 1, 2])
        #expect(plan.paragraphCount == 3)
        #expect(plan.firstSentence(ofParagraph: 1) == 2)
    }

    @Test("a line with no final dot is still a sentence") func noTerminator() {
        let plan = ReadingPlan.make(text: "Heading\nBody text here.")
        #expect(plan.sentences.map(\.text) == ["Heading", "Body text here."])
    }

    @Test("Arabic question mark and Arabic text are detected") func arabic() {
        let plan = ReadingPlan.make(text: "هل نلتقي غدا؟ نعم، بعد الظهر.")
        #expect(plan.language == .arabic)
        #expect(plan.sentences.count == 2)
    }

    @Test("ranges point back into the source text") func ranges() {
        let text = "Alpha beta. Gamma delta."
        let plan = ReadingPlan.make(text: text)
        let chars = Array(text)
        for sentence in plan.sentences {
            #expect(String(chars[sentence.range]) == sentence.text)
        }
    }

    @Test("an offset finds its sentence, or the next one") func offsets() {
        let plan = ReadingPlan.make(text: "Alpha beta. Gamma delta.")
        #expect(plan.sentenceIndex(atOrAfter: 0) == 0)
        #expect(plan.sentenceIndex(atOrAfter: 14) == 1)
        #expect(plan.sentenceIndex(atOrAfter: 11) == 1)   // in the gap between them
        #expect(plan.sentenceIndex(atOrAfter: 500) == nil)
    }

    @Test("empty and whitespace-only text makes an empty plan") func empty() {
        #expect(ReadingPlan.make(text: "").sentences.isEmpty)
        #expect(ReadingPlan.make(text: " \n \n").sentences.isEmpty)
    }
}

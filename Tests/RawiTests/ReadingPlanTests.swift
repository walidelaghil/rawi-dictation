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

    // MARK: - Hard-wrapped text (PDF, plain-text Mail, Terminal)

    /// The sentence's source characters with line breaks read as spaces.
    func source(_ text: String, _ sentence: ReadingSentence) -> String {
        String(Array(text)[sentence.range].map { $0.isNewline ? " " : $0 })
    }

    @Test("a hard-wrapped English paragraph reads as sentences, not lines") func wrappedEnglish() {
        let text = """
        The committee reviewed the proposal in detail and agreed that the
        second phase should begin in March, subject to the budget review
        scheduled for next week. Members asked for a revised timeline.

        The next meeting is on Tuesday.
        """
        let plan = ReadingPlan.make(text: text)
        #expect(plan.sentences.map(\.text) == [
            "The committee reviewed the proposal in detail and agreed that the second phase should begin in March, subject to the budget review scheduled for next week.",
            "Members asked for a revised timeline.",
            "The next meeting is on Tuesday.",
        ])
        #expect(plan.sentences.map(\.paragraph) == [0, 0, 1])
        for sentence in plan.sentences { #expect(source(text, sentence) == sentence.text) }
    }

    @Test("a hard-wrapped Arabic paragraph reads as sentences, not lines") func wrappedArabic() {
        let text = "أعلنت الوزارة اليوم عن فتح باب التسجيل في البرنامج الوطني\n"
            + "للطلاب المتفوقين في جميع المناطق، ويستمر التسجيل حتى\n"
            + "نهاية الشهر. هل يمكن التسجيل عبر الإنترنت؟ نعم.\n"
        let plan = ReadingPlan.make(text: text)
        #expect(plan.language == .arabic)
        #expect(plan.sentences.map(\.text) == [
            "أعلنت الوزارة اليوم عن فتح باب التسجيل في البرنامج الوطني للطلاب المتفوقين في جميع المناطق، ويستمر التسجيل حتى نهاية الشهر.",
            "هل يمكن التسجيل عبر الإنترنت؟",
            "نعم.",
        ])
        for sentence in plan.sentences { #expect(source(text, sentence) == sentence.text) }
    }

    @Test("a short line with no final mark is a heading and stands alone") func heading() {
        let plan = ReadingPlan.make(text: "Quarterly results\nRevenue grew in every region this quarter.")
        #expect(plan.sentences.map(\.text) == ["Quarterly results", "Revenue grew in every region this quarter."])
    }

    @Test("a line after a full stop starts a new paragraph") func afterStop() {
        let plan = ReadingPlan.make(text: "First line ends here.\nSecond line starts fresh and keeps going on.")
        #expect(plan.sentences.map(\.paragraph) == [0, 1])
    }

    @Test("mixed Arabic and English wrapped lines stay in their own script") func wrappedMixed() {
        let text = "Rawi reads the English and the العربية in this long line of\ntext together, as one sentence."
        let plan = ReadingPlan.make(text: text)
        #expect(plan.sentences.map(\.text) == [
            "Rawi reads the English and the العربية in this long line of text together, as one sentence."
        ])
    }

    // MARK: - Arabic punctuation and Windows line ends

    @Test("Arabic question mark and semicolon end sentences, and \\r\\n ends a paragraph") func arabicMarks() {
        let text = "هل وصلت؟ نعم؛ وصلت الآن.\r\nسطر جديد هنا."
        let plan = ReadingPlan.make(text: text)
        #expect(plan.sentences.map(\.text) == ["هل وصلت؟", "نعم؛", "وصلت الآن.", "سطر جديد هنا."])
        #expect(plan.sentences.map(\.paragraph) == [0, 0, 0, 1])
        let chars = Array(text)
        for sentence in plan.sentences { #expect(String(chars[sentence.range]) == sentence.text) }
    }

    @Test("a hard-wrapped line with \\r\\n is joined too") func wrappedCRLF() {
        let plan = ReadingPlan.make(text: "This sentence was written on a Windows machine and\r\nwrapped by the mail client.")
        #expect(plan.sentences.map(\.text) == [
            "This sentence was written on a Windows machine and wrapped by the mail client."
        ])
    }
}

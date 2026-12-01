import Testing
@testable import RawiCore

@Suite("Reading icon state") struct ReadingIconStateTests {
    @Test("saffron while working, muted while dictation has the mic") func tones() {
        #expect(ReadingIconStyle.tone(for: .reading) == .working)
        #expect(ReadingIconStyle.tone(for: .loading) == .working)
        #expect(ReadingIconStyle.tone(for: .paused) == .paused)
        #expect(ReadingIconStyle.tone(for: .pausedForDictation) == .dictating)
        #expect(ReadingIconStyle.tone(for: .finished) == .finished)
        #expect(ReadingIconStyle.tone(for: .failed(.noAccessibility)) == .needsYou)
        #expect(ReadingIconStyle.tone(for: .idle) == .idle)
    }

    @Test("the mark only moves while it is working") func working() {
        #expect(ReadingIconStyle.isWorking(.loading))
        #expect(ReadingIconStyle.isWorking(.reading))
        #expect(!ReadingIconStyle.isWorking(.paused))
        #expect(!ReadingIconStyle.isWorking(.pausedForDictation))
        #expect(!ReadingIconStyle.isWorking(.finished))
    }

    @Test("colours come from the brand tokens") func colours() {
        #expect(ReadingIconStyle.color(.working) == .saffron)
        #expect(ReadingIconStyle.color(.finished) == .verdigris)
        #expect(ReadingIconStyle.color(.needsYou) == .clay)
        #expect(ReadingIconStyle.color(.dictating) == .muted)
        #expect(ReadingIconStyle.color(.idle) == .muted)
    }

    @Test("banners say what is needed, and idle and reading have none") func banners() {
        #expect(ReadingIconStyle.banner(for: .idle, note: nil) == nil)
        #expect(ReadingIconStyle.banner(for: .reading, note: nil) == nil)
        #expect(ReadingIconStyle.banner(for: .loading, note: nil)?.title == "Getting the page…")
        #expect(ReadingIconStyle.banner(for: .failed(.noAccessibility), note: nil)?.title
                == "Rawi can’t read this page yet")
        #expect(ReadingIconStyle.banner(for: .failed(.nothingToRead), note: nil)?.title
                == "Nothing to read here")
        #expect(ReadingIconStyle.banner(for: .failed(.noVoice(.arabic)), note: nil)?.title
                == "No Arabic voice installed")
        #expect(ReadingIconStyle.banner(for: .reading, note: "Highlight only")?.title == "Highlight only")
        #expect(ReadingIconStyle.banner(for: .pausedForDictation, note: nil)?.title == "Paused for dictation")
    }

    @Test("a long note becomes a short title and a detail line") func longNote() {
        let note = "Highlight only. Without Accessibility, Rawi can’t see the rest of the page. "
            + "Allow it and Rawi reads on from your highlight."
        let banner = ReadingIconStyle.banner(for: .reading, note: note)
        #expect(banner?.title == "Highlight only")
        #expect(banner?.detail == "Without Accessibility, Rawi can’t see the rest of the page. "
            + "Allow it and Rawi reads on from your highlight.")
    }

    @Test("only errors wait to be dismissed") func sticky() {
        #expect(ReadingIconStyle.bannerIsSticky(.failed(.nothingToRead)))
        #expect(!ReadingIconStyle.bannerIsSticky(.loading))
        #expect(!ReadingIconStyle.bannerIsSticky(.finished))
    }

    @Test("speed cycles through the steps, inside the allowed range") func speeds() {
        #expect(ReadingIconStyle.nextSpeed(after: 1) == 1.25)
        #expect(ReadingIconStyle.nextSpeed(after: 2) == 3)
        #expect(ReadingIconStyle.nextSpeed(after: 3) == 0.75)
        // An off-step speed from settings goes to the next step above it.
        #expect(ReadingIconStyle.nextSpeed(after: 1.1) == 1.25)
        for step in ReadingIconStyle.speedSteps {
            #expect(ReadingSettings.speedRange.contains(step))
        }
        #expect(ReadingIconStyle.speedLabel(1) == "1×")
        #expect(ReadingIconStyle.speedLabel(1.25) == "1.25×")
        #expect(ReadingIconStyle.speedLabel(2) == "2×")
        #expect(ReadingIconStyle.speedLabel(0.75) == "0.75×")
    }

    @Test("time left is rough, and gets shorter at higher speed") func timeLeft() {
        #expect(ReadingIconStyle.timeLeft(characters: 100, speed: 1) == "Under a minute left")
        #expect(ReadingIconStyle.timeLeft(characters: 1800, speed: 1) == "About 2 min left")
        #expect(ReadingIconStyle.timeLeft(characters: 1800, speed: 2) == "About 1 min left")
    }

    @Test("jump-to rows show the opening words, Arabic as written") func paragraphLabel() {
        #expect(ReadingIconStyle.paragraphLabel("One two three.") == "One two three.")
        #expect(ReadingIconStyle.paragraphLabel("one two three four five six seven eight nine")
                == "one two three four five six seven…")
        #expect(ReadingIconStyle.paragraphLabel("مرحبا بكم في راوي") == "مرحبا بكم في راوي")
    }

    @Test("the counter never reads past the end") func counter() {
        #expect(ReadingIconStyle.counter(position: 0, count: 12) == "1/12")
        #expect(ReadingIconStyle.counter(position: 12, count: 12) == "12/12")
        #expect(ReadingIconStyle.counter(position: 0, count: 0) == "0/0")
    }
}

import Testing
@testable import RawiCore

@MainActor
@Suite("Reading session") struct ReadingSessionTests {
    let text = "One. Two. Three.\n\nFour. Five."
    func make() -> (ReadingSession, FakeSpeechEngine, ReadingPlan) {
        let engine = FakeSpeechEngine()
        let session = ReadingSession(engine: engine) { language in
            engine.voices.first { $0.language == language }
        }
        return (session, engine, ReadingPlan.make(text: text))
    }

    @Test("it reads sentence after sentence and then finishes") func readsThrough() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        #expect(s.state == .reading)
        #expect(e.spoken == ["Four."])
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Four.", "Five."])
        e.finishCurrent(); await settle()
        #expect(s.state == .finished)
    }

    @Test("only-that reads one sentence and stops") func onlyThat() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 1, onlyThat: true)
        await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two."])
        #expect(s.state == .finished)
    }

    @Test("starting from a sentence reads that one first and prepares the next") func prepareAhead() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 2, onlyThat: false)
        await settle()
        #expect(e.spoken == ["Three."])
        #expect(e.prepared == ["Four."])
    }

    @Test("pause holds the engine and resume continues") func pauseResume() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        #expect(s.state == .paused)
        #expect(e.paused)
        s.togglePause()
        #expect(s.state == .reading)
        #expect(!e.paused)
    }

    @Test("next skips a sentence and previous goes back") func skip() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 1, onlyThat: false)
        await settle()
        s.next(unit: .sentence); await settle()
        #expect(e.spoken.last == "Three.")
        s.previous(unit: .sentence); await settle()
        #expect(e.spoken.last == "Two.")
    }

    @Test("next by paragraph lands on the first sentence of the next paragraph") func skipParagraph() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.next(unit: .paragraph); await settle()
        #expect(e.spoken.last == "Four.")
    }

    @Test("jumping outside the queue re-queues from there to the end") func jumpOutside() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        s.jump(toSentence: 0); await settle()
        #expect(e.spoken.last == "One.")
        #expect(s.queue == [0, 1, 2, 3, 4])
    }

    @Test("dictation pauses the reader and resumes it after") func dictation() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.setDictating(true)
        #expect(s.state == .pausedForDictation)
        #expect(e.paused)
        s.setDictating(false)
        #expect(s.state == .reading)
        #expect(!e.paused)
    }

    @Test("dictation does not wake a reader the user paused") func dictationRespectsPause() async {
        let (s, _, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.setDictating(true); s.setDictating(false)
        #expect(s.state == .paused)
    }

    @Test("stop goes idle and silences the engine") func stop() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.stop()
        #expect(s.state == .idle)
        #expect(e.stopCount >= 1)
    }

    @Test("no voice for the language fails with a name for it") func noVoice() async {
        let engine = FakeSpeechEngine()
        let s = ReadingSession(engine: engine) { _ in nil }
        s.start(plan: ReadingPlan.make(text: "هذا نص. وهذا آخر."), from: 0, onlyThat: false)
        #expect(s.state == .failed(.noVoice(.arabic)))
    }

    @Test("an empty plan is nothing to read") func empty() async {
        let (s, _, _) = make()
        s.start(plan: ReadingPlan.make(text: " "), from: 0, onlyThat: false)
        #expect(s.state == .failed(.nothingToRead))
    }

    @Test("speed applies from the next sentence") func speed() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.speed = 2
        e.finishCurrent(); await settle()
        #expect(e.speeds == [1, 2])
    }

    @Test("skipping during dictation stays quiet until dictation ends") func skipDuringDictation() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.setDictating(true)
        let before = e.spoken
        s.next(unit: .sentence); await settle()
        #expect(s.state == .pausedForDictation)
        #expect(e.spoken == before)
        #expect(s.currentSentence == 1)
        s.setDictating(false); await settle()
        #expect(s.state == .reading)
        #expect(e.spoken.last == "Two.")
    }

    @Test("jump does nothing when there is nothing to read") func jumpGuard() async {
        let (s, e, plan) = make()
        s.jump(toSentence: 0); await settle()
        #expect(s.state == .idle)
        #expect(e.spoken.isEmpty)
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.fail(.nothingToRead)
        s.jump(toSentence: 1); await settle()
        #expect(s.state == .failed(.nothingToRead))
        #expect(e.spoken == ["One."])
    }

    @Test("clicking a sentence after finishing replays from there") func jumpAfterFinished() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        e.finishCurrent(); await settle()
        e.finishCurrent(); await settle()
        #expect(s.state == .finished)
        s.jump(toSentence: 1); await settle()
        #expect(s.state == .reading)
        #expect(e.spoken.last == "Two.")
    }

    @Test("skipping out of a user pause releases the pause and speaks") func skipFromPause() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.next(unit: .sentence); await settle()
        #expect(!e.paused)
        #expect(s.state == .reading)
        #expect(e.spoken.last == "Two.")
    }

    @Test("a new read after a pause is not silent") func startAfterPause() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.start(plan: plan, from: 3, onlyThat: false); await settle()
        #expect(!e.paused)
        #expect(s.state == .reading)
        #expect(e.spoken.last == "Four.")
    }

    @Test("pause, stop, then a new read speaks") func stopAfterPause() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.stop()
        s.start(plan: plan, from: 1, onlyThat: false); await settle()
        #expect(!e.paused)
        #expect(e.spoken.last == "Two.")
    }

    @Test("jumping out of a user pause still speaks") func jumpFromPause() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.jump(toSentence: 4); await settle()
        #expect(!e.paused)
        #expect(s.state == .reading)
        #expect(e.spoken.last == "Five.")
    }

    @Test("skipping past the end during dictation, then clicking a sentence, speaks when dictation ends")
    func dictationSkipPastEndThenJump() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        s.setDictating(true)
        s.next(unit: .paragraph); await settle()
        #expect(s.state == .finished)
        s.jump(toSentence: 0); await settle()
        // Not into the microphone: it waits for dictation, then speaks from the click.
        #expect(s.state == .pausedForDictation)
        #expect(e.spoken.last == "Four.")
        s.setDictating(false); await settle()
        #expect(!e.paused)
        #expect(s.state == .reading)
        #expect(e.spoken.last == "One.")
    }

    // MARK: - A range of sentences

    @Test("from one sentence through another, then finished") func through() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 1, through: 3)
        await settle()
        e.finishCurrent(); await settle()
        e.finishCurrent(); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three.", "Four."])
        #expect(s.state == .finished)
    }

    @Test("an end before the start reads just the start") func throughBackwards() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 2, through: 0)
        await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Three."])
        #expect(s.state == .finished)
    }

    // MARK: - Paused by you, then dictation

    @Test("a jump while you paused and dictation is on stays quiet until dictation ends") func jumpPausedDictating() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.setDictating(true)
        s.jump(toSentence: 3)
        await settle()
        #expect(e.spoken == ["One."])
        #expect(s.state == .pausedForDictation)
        s.setDictating(false)
        await settle()
        #expect(e.spoken == ["One.", "Four."])
        #expect(s.state == .reading)
    }

    @Test("a skip while you paused and dictation is on stays quiet too") func skipPausedDictating() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.setDictating(true)
        s.next(unit: .sentence)
        await settle()
        #expect(e.spoken == ["One."])
        s.setDictating(false)
        await settle()
        #expect(e.spoken == ["One.", "Two."])
    }

    @Test("resuming while dictation is on waits for dictation to end") func resumeWhileDictating() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.setDictating(true)
        s.togglePause()
        #expect(s.state == .pausedForDictation)
        #expect(e.paused)
        s.setDictating(false)
        #expect(s.state == .reading)
        #expect(!e.paused)
    }

    @Test("without dictation a jump while paused reads at once, as before") func jumpPausedNoDictation() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.jump(toSentence: 3)
        await settle()
        #expect(e.spoken == ["One.", "Four."])
        #expect(s.state == .reading)
    }

    // MARK: - Arabic

    @Test("an Arabic plan is spoken with the Arabic voice") func arabicVoice() async {
        let (s, e, _) = make()
        s.start(plan: ReadingPlan.make(text: "مرحبا. كيف حالك؟"), from: 0, onlyThat: false)
        await settle()
        #expect(e.voicesUsed.map(\.language) == [.arabic])
    }

    @Test("an Arabic plan with only English voices fails with no Arabic voice") func arabicNoVoice() async {
        let engine = FakeSpeechEngine()
        engine.voices = engine.voices.filter { $0.language == .english }
        let s = ReadingSession(engine: engine) { language in engine.voices.first { $0.language == language } }
        s.start(plan: ReadingPlan.make(text: "مرحبا. كيف حالك؟"), from: 0, onlyThat: false)
        await settle()
        #expect(s.state == .failed(.noVoice(.arabic)))
        #expect(engine.spoken.isEmpty)
    }
}


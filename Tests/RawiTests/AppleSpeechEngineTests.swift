import Testing
import AVFoundation
@testable import RawiCore

/// Stands in for AVSpeechSynthesizer. It never makes a sound, and the test
/// decides when (and whether) each utterance's callback arrives.
@MainActor
final class FakeSynthesizer: SynthesizerDriving {
    var onEvent: ((ObjectIdentifier, SpeechOutcome) -> Void)?
    private(set) var spoken: [AVSpeechUtterance] = []
    private(set) var calls: [String] = []
    private(set) var isPaused = false

    func speak(_ utterance: AVSpeechUtterance) { spoken.append(utterance); calls.append("speak") }
    func pause(at boundary: AVSpeechBoundary) {
        isPaused = true
        calls.append(boundary == .immediate ? "pause(immediate)" : "pause(word)")
    }
    func continueSpeaking() { isPaused = false; calls.append("continue") }
    // Like the real one: stopping does not clear a pause.
    func stop() { calls.append("stop") }

    /// Delivers the callback the real synthesizer would send, as late as the test likes.
    func deliver(_ utterance: AVSpeechUtterance, _ outcome: SpeechOutcome) {
        onEvent?(ObjectIdentifier(utterance), outcome)
    }
}

@MainActor
@Suite("Apple speech engine") struct AppleSpeechEngineTests {
    let voice = SpeechVoice(id: "test", name: "Test", language: .english, isNatural: false)

    func make() -> (AppleSpeechEngine, FakeSynthesizer) {
        let driver = FakeSynthesizer()
        let engine = AppleSpeechEngine(driver: driver, voiceLookup: { _ in AVSpeechSynthesisVoice() })
        return (engine, driver)
    }

    @Test("a stop then a new speak: the old callback, arriving late, does not end the new sentence")
    func lateCallbackAfterStop() async {
        let (engine, driver) = make()
        var first: SpeechOutcome?
        var second: SpeechOutcome?
        Task { first = try await engine.speak("One.", voice: voice, speed: 1) }
        await settle()
        engine.stop()
        Task { second = try await engine.speak("Two.", voice: voice, speed: 1) }
        await settle()
        #expect(first == .stopped)
        // The real synthesizer reports the stopped utterance through didFinish, late.
        driver.deliver(driver.spoken[0], .finished)
        await settle()
        #expect(second == nil)
        driver.deliver(driver.spoken[1], .finished)
        await settle()
        #expect(second == .finished)
    }

    @Test("didFinish is finished and didCancel is stopped") func callbacks() async {
        let (engine, driver) = make()
        var outcomes: [SpeechOutcome] = []
        Task { outcomes.append(try await engine.speak("One.", voice: voice, speed: 1)) }
        await settle()
        driver.deliver(driver.spoken[0], .finished)
        await settle()
        Task { outcomes.append(try await engine.speak("Two.", voice: voice, speed: 1)) }
        await settle()
        driver.deliver(driver.spoken[1], .stopped)
        await settle()
        #expect(outcomes == [.finished, .stopped])
    }

    @Test("stop when idle is harmless") func stopIdle() {
        let (engine, driver) = make()
        engine.stop()
        engine.stop()
        #expect(driver.calls == ["stop", "stop"])
    }

    @Test("two stops and a late callback resume the sentence once") func noDoubleResume() async {
        let (engine, driver) = make()
        var outcomes: [SpeechOutcome] = []
        Task { outcomes.append(try await engine.speak("One.", voice: voice, speed: 1)) }
        await settle()
        engine.stop()
        engine.stop()
        driver.deliver(driver.spoken[0], .finished)
        await settle()
        #expect(outcomes == [.stopped])
    }

    @Test("pause is immediate and resume continues") func pauseResume() {
        let (engine, driver) = make()
        engine.pause()
        engine.resume()
        #expect(driver.calls == ["pause(immediate)", "continue"])
    }

    @Test("stop clears a pause") func stopClearsPause() {
        let (engine, driver) = make()
        engine.pause()
        engine.stop()
        #expect(driver.calls == ["pause(immediate)", "stop", "continue"])
        #expect(!driver.isPaused)
    }

    @Test("an unknown voice throws instead of speaking in the system voice") func unknownVoice() async {
        let driver = FakeSynthesizer()
        let engine = AppleSpeechEngine(driver: driver)
        let missing = SpeechVoice(id: "com.rawi.no-such-voice", name: "None", language: .arabic, isNatural: false)
        var thrown: Error?
        Task {
            do { _ = try await engine.speak("مرحبا.", voice: missing, speed: 1) } catch { thrown = error }
        }
        await settle()
        #expect(thrown as? SpeechEngineError == .voiceUnavailable("com.rawi.no-such-voice"))
        #expect(driver.spoken.isEmpty)
    }
}

@MainActor
@Suite("Apple speech engine: a pause while nothing is speaking") struct AppleSpeechEnginePauseTests {
    let voice = SpeechVoice(id: "test", name: "Test", language: .english, isNatural: false)

    func make() -> (AppleSpeechEngine, FakeSynthesizer) {
        let driver = FakeSynthesizer()
        return (AppleSpeechEngine(driver: driver, voiceLookup: { _ in AVSpeechSynthesisVoice() }), driver)
    }

    @Test("a pause before the first sentence holds it until resume") func pauseBeforeFirst() async {
        let (engine, driver) = make()
        engine.pause()
        var outcome: SpeechOutcome?
        Task { outcome = try await engine.speak("One.", voice: voice, speed: 1) }
        await settle()
        #expect(driver.spoken.isEmpty)
        engine.resume()
        #expect(driver.spoken.count == 1)
        driver.deliver(driver.spoken[0], .finished)
        await settle()
        #expect(outcome == .finished)
    }

    @Test("a pause between sentences holds the next one") func pauseInGap() async {
        let (engine, driver) = make()
        Task { _ = try await engine.speak("One.", voice: voice, speed: 1) }
        await settle()
        driver.deliver(driver.spoken[0], .finished)
        await settle()
        engine.pause()
        Task { _ = try await engine.speak("Two.", voice: voice, speed: 1) }
        await settle()
        #expect(driver.spoken.count == 1)
        engine.resume()
        #expect(driver.spoken.count == 2)
    }

    @Test("stop drops a held sentence and clears the pause") func stopDropsHeld() async {
        let (engine, driver) = make()
        engine.pause()
        var first: SpeechOutcome?
        Task { first = try await engine.speak("One.", voice: voice, speed: 1) }
        await settle()
        engine.stop()
        await settle()
        #expect(first == .stopped)
        engine.resume()
        #expect(driver.spoken.isEmpty)
        Task { _ = try await engine.speak("Two.", voice: voice, speed: 1) }
        await settle()
        #expect(driver.spoken.count == 1)
    }

    @Test("an unknown voice has a message a person can read") func readableError() {
        let message = SpeechEngineError.voiceUnavailable("com.apple.voice.majed").localizedDescription
        #expect(message.contains("voice"))
        #expect(!message.contains("operation couldn"))
    }
}

@Suite("Synthesizer callbacks reach the main actor") struct MainHopTests {
    @Test("a callback from a background thread runs on the main thread") func background() async {
        let ranOnMain = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global().async {
                MainHop.run { c.resume(returning: Thread.isMainThread) }
            }
        }
        #expect(ranOnMain)
    }

    @Test("a callback on the main thread runs right away") func main() async {
        let ran = await MainActor.run { () -> Bool in
            final class Box: @unchecked Sendable { var ran = false }
            let box = Box()
            MainHop.run { box.ran = true }
            return box.ran
        }
        #expect(ran)
    }
}

@Suite("Apple voice list") struct AppleVoiceListTests {
    typealias C = AppleSpeechEngine.VoiceCandidate

    @Test("novelty voices are left out, other languages too") func filters() {
        let list = AppleSpeechEngine.speechVoices(from: [
            C(id: "1", name: "Bells", language: "en-US", quality: 1, isNovelty: true),
            C(id: "2", name: "Samantha", language: "en-US", quality: 1, isNovelty: false),
            C(id: "3", name: "Amélie", language: "fr-CA", quality: 1, isNovelty: false),
            C(id: "4", name: "Majed", language: "ar-001", quality: 1, isNovelty: false),
        ])
        #expect(list.map(\.name) == ["Samantha", "Majed"] || list.map(\.name) == ["Majed", "Samantha"])
        #expect(list.allSatisfy { !$0.isNatural })
        #expect(list.first { $0.name == "Majed" }?.language == .arabic)
    }

    @Test("within a language, higher quality comes first") func sorts() {
        let list = AppleSpeechEngine.speechVoices(from: [
            C(id: "1", name: "Plain", language: "en-US", quality: 1, isNovelty: false),
            C(id: "2", name: "Premium", language: "en-GB", quality: 3, isNovelty: false),
            C(id: "3", name: "Majed", language: "ar-001", quality: 1, isNovelty: false),
            C(id: "4", name: "Enhanced", language: "en-US", quality: 2, isNovelty: false),
            C(id: "5", name: "Plain2", language: "en-AU", quality: 1, isNovelty: false),
        ])
        #expect(list.filter { $0.language == .english }.map(\.name) == ["Premium", "Enhanced", "Plain", "Plain2"])
        #expect(VoiceChooser.choose(language: .english, preferred: "", from: list)?.name == "Premium")
    }
}

import AVFoundation

/// Apple's synthesizer: always there, and the only engine for Arabic.
@MainActor
public final class AppleSpeechEngine: NSObject, SpeechEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<SpeechOutcome, Never>?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public var voices: [SpeechVoice] {
        AVSpeechSynthesisVoice.speechVoices().compactMap { voice in
            let language: ReadingLanguage
            if voice.language.hasPrefix("ar") { language = .arabic }
            else if voice.language.hasPrefix("en") { language = .english }
            else { return nil }
            return SpeechVoice(id: voice.identifier, name: voice.name, language: language,
                               isNatural: false)
        }
    }

    /// 1x is the system's default rate. The scale is not linear, so 2x lands near
    /// the top of what AVFoundation allows and 3x is clamped to it; the natural
    /// voices have their own speed control.
    public nonisolated static func rate(forSpeed speed: Double) -> Float {
        let raw = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        return min(max(raw, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }

    public func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voice.id)
        utterance.rate = Self.rate(forSpeed: speed)
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            synthesizer.speak(utterance)
        }
    }

    public func pause() { synthesizer.pauseSpeaking(at: .word) }
    public func resume() { synthesizer.continueSpeaking() }
    public func stop() { synthesizer.stopSpeaking(at: .immediate) }

    // The delegate calls arrive on the main thread.
    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer,
                                              didFinish utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated { self.resolve(.finished) }
    }
    nonisolated public func speechSynthesizer(_ s: AVSpeechSynthesizer,
                                              didCancel utterance: AVSpeechUtterance) {
        MainActor.assumeIsolated { self.resolve(.stopped) }
    }

    private func resolve(_ outcome: SpeechOutcome) {
        let c = continuation; continuation = nil
        c?.resume(returning: outcome)
    }
}

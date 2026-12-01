import AVFoundation

public enum SpeechEngineError: Error, Equatable {
    case voiceUnavailable(String)
}

/// What AppleSpeechEngine needs from a synthesizer. The real one is
/// AVSpeechSynthesizer; tests use a fake that delivers callbacks when told.
@MainActor
protocol SynthesizerDriving: AnyObject {
    /// Called with the utterance's identity when it finishes or is cancelled.
    var onEvent: ((ObjectIdentifier, SpeechOutcome) -> Void)? { get set }
    var isPaused: Bool { get }
    func speak(_ utterance: AVSpeechUtterance)
    func pause(at boundary: AVSpeechBoundary)
    func continueSpeaking()
    func stop()
}

/// Apple's synthesizer: always there, and the only engine for Arabic.
@MainActor
public final class AppleSpeechEngine: SpeechEngine {
    private let driver: SynthesizerDriving
    private let voiceLookup: (String) -> AVSpeechSynthesisVoice?
    /// Every sentence still waiting for its outcome, keyed by its utterance. The
    /// utterance is kept so its identity cannot be reused while it is pending.
    private var pending: [ObjectIdentifier: (AVSpeechUtterance, CheckedContinuation<SpeechOutcome, Never>)] = [:]

    public convenience init() {
        self.init(driver: AVSynthesizerDriver())
    }

    init(driver: SynthesizerDriving,
         voiceLookup: @escaping (String) -> AVSpeechSynthesisVoice? = { AVSpeechSynthesisVoice(identifier: $0) }) {
        self.driver = driver
        self.voiceLookup = voiceLookup
        // The synthesizer reports a stopped utterance late, through didFinish, and
        // after the next speak has started. Only the utterance a callback names is
        // resolved, and one stop() already resolved is ignored.
        driver.onEvent = { [weak self] id, outcome in
            self?.pending.removeValue(forKey: id)?.1.resume(returning: outcome)
        }
    }

    /// The facts about an installed voice that decide whether and where it is listed.
    struct VoiceCandidate: Sendable {
        let id: String
        let name: String
        let language: String
        let quality: Int
        let isNovelty: Bool
    }

    /// Arabic and English voices without the novelty ones (Bells, Bubbles, ...),
    /// best quality first (so within each language too), otherwise in the system order.
    nonisolated static func speechVoices(from candidates: [VoiceCandidate]) -> [SpeechVoice] {
        candidates.enumerated().compactMap { index, voice -> (Int, Int, SpeechVoice)? in
            guard !voice.isNovelty else { return nil }
            let language: ReadingLanguage
            if voice.language.hasPrefix("ar") { language = .arabic }
            else if voice.language.hasPrefix("en") { language = .english }
            else { return nil }
            return (voice.quality, index,
                    SpeechVoice(id: voice.id, name: voice.name, language: language, isNatural: false))
        }
        .sorted { a, b in a.0 != b.0 ? a.0 > b.0 : a.1 < b.1 }
        .map(\.2)
    }

    public var voices: [SpeechVoice] {
        Self.speechVoices(from: AVSpeechSynthesisVoice.speechVoices().map {
            VoiceCandidate(id: $0.identifier, name: $0.name, language: $0.language,
                           quality: $0.quality.rawValue,
                           isNovelty: $0.voiceTraits.contains(.isNoveltyVoice))
        })
    }

    /// 1x is the system's default rate. The scale is not linear, so 2x lands near
    /// the top of what AVFoundation allows and 3x is clamped to it; the natural
    /// voices have their own speed control.
    /// A speed that is not a positive number reads at 1x.
    public nonisolated static func rate(forSpeed speed: Double) -> Float {
        let speed = speed.isFinite && speed > 0 ? speed : 1
        let raw = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        return min(max(raw, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }

    public func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        let utterance = AVSpeechUtterance(string: text)
        // A nil voice speaks in the system default, which could be English reading Arabic.
        guard let avVoice = voiceLookup(voice.id) else {
            throw SpeechEngineError.voiceUnavailable(voice.id)
        }
        utterance.voice = avVoice
        utterance.rate = Self.rate(forSpeed: speed)
        return await withCheckedContinuation { continuation in
            pending[ObjectIdentifier(utterance)] = (utterance, continuation)
            driver.speak(utterance)
        }
    }

    // `.word` followed quickly by continueSpeaking leaves the synthesizer paused for
    // good on macOS 26; `.immediate` does not.
    public func pause() { driver.pause(at: .immediate) }
    public func resume() { driver.continueSpeaking() }

    /// Resolves every waiting sentence as stopped right away (the synthesizer's own
    /// callback comes later, if at all), then silences it and clears any pause.
    public func stop() {
        let waiting = pending.values.map(\.1)
        pending.removeAll()
        for continuation in waiting { continuation.resume(returning: .stopped) }
        driver.stop()
        if driver.isPaused { driver.continueSpeaking() }
    }
}

/// The real synthesizer behind SynthesizerDriving.
@MainActor
final class AVSynthesizerDriver: NSObject, SynthesizerDriving, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    var onEvent: ((ObjectIdentifier, SpeechOutcome) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isPaused: Bool { synthesizer.isPaused }
    func speak(_ utterance: AVSpeechUtterance) { synthesizer.speak(utterance) }
    func pause(at boundary: AVSpeechBoundary) { synthesizer.pauseSpeaking(at: boundary) }
    func continueSpeaking() { synthesizer.continueSpeaking() }
    func stop() { synthesizer.stopSpeaking(at: .immediate) }

    // The delegate calls arrive on the main thread.
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        MainActor.assumeIsolated { self.onEvent?(id, .finished) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        MainActor.assumeIsolated { self.onEvent?(id, .stopped) }
    }
}

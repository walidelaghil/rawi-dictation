import Foundation

public struct SpeechVoice: Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let language: ReadingLanguage
    /// True for the downloaded natural voices, false for Apple's.
    public let isNatural: Bool

    public init(id: String, name: String, language: ReadingLanguage, isNatural: Bool) {
        self.id = id; self.name = name; self.language = language; self.isNatural = isNatural
    }
}

public enum SpeechOutcome: Sendable { case finished, stopped }

/// Anything that can say a sentence. Apple's synthesizer is the floor; a natural
/// voice is another conformer, so the session never learns which one it has.
@MainActor
public protocol SpeechEngine: AnyObject {
    var voices: [SpeechVoice] { get }
    /// Returns when the sentence has been spoken, or when `stop()` cut it short.
    func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome
    /// A hint that this is the next sentence, so an engine that has to synthesise
    /// ahead of time can start. Apple's needs nothing.
    func prepare(_ text: String, voice: SpeechVoice)
    func pause()
    func resume()
    /// Ends the current sentence (its `speak` returns `.stopped`) and clears any
    /// pause, so the next `speak` is heard. Callers never need to resume after it.
    func stop()
}

public extension SpeechEngine {
    func prepare(_ text: String, voice: SpeechVoice) {}
}

public enum VoiceChooser {
    /// The voice for a language, or nil when none is installed.
    ///
    /// Arabic only ever gets an Arabic voice: an English voice reading Arabic
    /// script is not a degraded read, it is noise. English prefers the voice you
    /// picked, then a natural one, then Apple's.
    public static func choose(language: ReadingLanguage, preferred: String,
                              from voices: [SpeechVoice]) -> SpeechVoice? {
        let candidates = voices.filter { $0.language == language }
        if let pick = candidates.first(where: { $0.name == preferred }) { return pick }
        if language == .english, let natural = candidates.first(where: \.isNatural) { return natural }
        return candidates.first(where: { !$0.isNatural }) ?? candidates.first
    }
}

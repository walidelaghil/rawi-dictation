import Foundation
@testable import RawiCore

@MainActor
final class FakeSpeechEngine: SpeechEngine {
    var voices: [SpeechVoice] = [
        SpeechVoice(id: "ava", name: "Ava", language: .english, isNatural: false),
        SpeechVoice(id: "majed", name: "Majed", language: .arabic, isNatural: false),
    ]
    private(set) var spoken: [String] = []
    private(set) var speeds: [Double] = []
    private(set) var voicesUsed: [SpeechVoice] = []
    private(set) var prepared: [String] = []
    private(set) var paused = false
    private(set) var stopCount = 0
    private var continuation: CheckedContinuation<SpeechOutcome, Never>?

    func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        spoken.append(text)
        speeds.append(speed)
        voicesUsed.append(voice)
        return await withCheckedContinuation { new in
            let old = continuation
            continuation = new
            old?.resume(returning: .stopped)
        }
    }
    func prepare(_ text: String, voice: SpeechVoice) { prepared.append(text) }
    func pause() { paused = true }
    func resume() { paused = false }
    func stop() {
        stopCount += 1
        paused = false
        let c = continuation; continuation = nil
        c?.resume(returning: .stopped)
    }
    /// The test says the current sentence has been spoken.
    func finishCurrent() {
        let c = continuation; continuation = nil
        c?.resume(returning: .finished)
    }
}

/// Lets the session's task run until it is waiting on the engine again.
@MainActor func settle() async { for _ in 0..<10 { await Task.yield() } }

/// A text source whose reads suspend until the test releases them, in call order.
@MainActor
final class GatedSource: TextSourcing {
    private var pending: [CheckedContinuation<Result<PageText, Error>, Never>] = []
    var callCount = 0
    /// Whether each read's task had been cancelled by the time it was released,
    /// as a real source sees it before posting its next keystroke.
    private(set) var cancelledAtRelease: [Bool] = []
    func readPage() async throws -> PageText {
        callCount += 1
        let result = await withCheckedContinuation { pending.append($0) }
        cancelledAtRelease.append(Task.isCancelled)
        return try result.get()
    }
    /// Lets the read that started at `index` (0 = first) return.
    func release(_ index: Int, _ result: Result<PageText, Error>) {
        pending[index].resume(returning: result)
    }
}

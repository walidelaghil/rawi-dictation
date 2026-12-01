import Foundation

public enum ReadingFailure: Equatable, Sendable {
    case noAccessibility
    case nothingToRead
    case noVoice(ReadingLanguage)
    case engine(String)
}

public enum ReadingState: Equatable, Sendable {
    case idle, loading, reading, paused, pausedForDictation, finished
    case failed(ReadingFailure)
}

/// One read, from the first sentence to the last.
///
/// The engine says one sentence at a time and this decides which. Skipping,
/// jumping and stopping all work the same way: bump `runID`, silence the engine,
/// and let the old loop notice it is stale and leave.
@MainActor
public final class ReadingSession: ObservableObject {
    @Published public private(set) var state: ReadingState = .idle
    @Published public private(set) var plan: ReadingPlan?
    /// Sentence indices still to read, in order.
    @Published public private(set) var queue: [Int] = []
    @Published public private(set) var position = 0
    @Published public var speed: Double = 1

    private let engine: SpeechEngine
    private let voiceFor: (ReadingLanguage) -> SpeechVoice?
    private var runID = 0
    private var task: Task<Void, Never>?
    private var voice: SpeechVoice?
    /// A skip landed while dictation held the reader; speak from the new position when it ends.
    private var needsRestart = false
    /// Dictation has the microphone, whatever state the reader is in. A reader
    /// you paused yourself is not `.pausedForDictation`, but must not start
    /// talking either.
    private var dictating = false

    public init(engine: SpeechEngine, voiceFor: @escaping (ReadingLanguage) -> SpeechVoice?) {
        self.engine = engine
        self.voiceFor = voiceFor
    }

    public var currentSentence: Int? {
        position < queue.count ? queue[position] : nil
    }

    public func begin() { cancelRun(); state = .loading }

    public func fail(_ failure: ReadingFailure) {
        cancelRun()
        plan = nil; queue = []; position = 0
        state = .failed(failure)
    }

    public func start(plan: ReadingPlan, from sentence: Int, onlyThat: Bool) {
        start(plan: plan, from: sentence, through: onlyThat ? sentence : nil)
    }

    /// Reads from `sentence` through `last` (inclusive), or to the end when `last` is nil.
    public func start(plan: ReadingPlan, from sentence: Int, through last: Int?) {
        cancelRun()
        guard !plan.sentences.isEmpty else { state = .failed(.nothingToRead); return }
        guard let voice = voiceFor(plan.language) else {
            state = .failed(.noVoice(plan.language)); return
        }
        let first = min(max(sentence, 0), plan.sentences.count - 1)
        let end = min(max(last ?? plan.sentences.count - 1, first), plan.sentences.count - 1)
        self.plan = plan
        self.voice = voice
        queue = Array(first...end)
        position = 0
        state = .reading
        run()
    }

    public func togglePause() {
        switch state {
        case .reading: engine.pause(); state = .paused
        case .paused:
            // Resuming into the microphone: wait for dictation to end instead.
            if dictating { state = .pausedForDictation } else { engine.resume(); state = .reading }
        default: break
        }
    }

    public func next(unit: ReadingSkip) { move(by: 1, unit: unit) }
    public func previous(unit: ReadingSkip) { move(by: -1, unit: unit) }

    public func jump(toSentence index: Int) {
        guard let plan, index >= 0, index < plan.sentences.count else { return }
        switch state {
        case .reading, .paused, .pausedForDictation, .finished: break
        default: return
        }
        if let at = queue.firstIndex(of: index) {
            position = at
        } else {
            queue = Array(index..<plan.sentences.count)
            position = 0
        }
        if state == .pausedForDictation {
            // Silence the old sentence, but stay quiet until dictation ends.
            cancelRunKeepingState()
            needsRestart = true
        } else {
            restart()
        }
    }

    /// Dictation takes the microphone, and a reader talking over you is useless.
    /// A reader you paused yourself stays paused when dictation ends.
    public func setDictating(_ on: Bool) {
        dictating = on
        if on, state == .reading {
            engine.pause(); state = .pausedForDictation
        } else if !on, state == .pausedForDictation {
            if needsRestart {
                restart()
            } else {
                engine.resume(); state = .reading
            }
        }
    }

    public func stop() {
        cancelRun()
        plan = nil; queue = []; position = 0
        state = .idle
    }

    // MARK: - Internals

    private func move(by step: Int, unit: ReadingSkip) {
        guard let plan, state == .reading || state == .paused || state == .pausedForDictation,
              let current = currentSentence else { return }
        var target = current + step
        if unit == .paragraph {
            let paragraph = plan.sentences[current].paragraph
            if step > 0 {
                target = plan.firstSentence(ofParagraph: paragraph + 1) ?? plan.sentences.count
            } else {
                let startOfThis = plan.firstSentence(ofParagraph: paragraph) ?? 0
                // Pressing back mid-paragraph goes to its start; pressing it again
                // at the start goes to the previous paragraph.
                target = current > startOfThis
                    ? startOfThis
                    : (plan.firstSentence(ofParagraph: max(paragraph - 1, 0)) ?? 0)
            }
        }
        if target >= plan.sentences.count { finish(); return }
        jump(toSentence: max(target, 0))
    }

    private func restart() {
        // cancelRunKeepingState() stops the engine, and stop() clears any pause.
        cancelRunKeepingState()
        if dictating {
            // Never into the microphone: speak from here when dictation ends.
            needsRestart = true
            state = .pausedForDictation
            return
        }
        state = .reading
        run()
    }

    private func run() {
        runID += 1
        let id = runID
        task = Task { [weak self] in await self?.loop(id) }
    }

    private func loop(_ id: Int) async {
        while id == runID, position < queue.count, let plan, let voice {
            let sentence = plan.sentences[queue[position]]
            if position + 1 < queue.count {
                engine.prepare(plan.sentences[queue[position + 1]].text, voice: voice)
            }
            let outcome: SpeechOutcome
            do {
                outcome = try await engine.speak(sentence.text, voice: voice, speed: speed)
            } catch {
                if id == runID { state = .failed(.engine(error.localizedDescription)) }
                return
            }
            guard id == runID else { return }
            if outcome == .finished { position += 1 } else { return }
        }
        if id == runID { finish() }
    }

    private func finish() {
        cancelRunKeepingState()
        state = .finished
    }

    private func cancelRun() {
        cancelRunKeepingState()
        state = .idle
    }

    private func cancelRunKeepingState() {
        runID += 1
        needsRestart = false
        task?.cancel()
        task = nil
        engine.stop()
    }
}

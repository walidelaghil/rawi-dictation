import Foundation

@MainActor
public final class ReadingController: ObservableObject {
    public let session: ReadingSession
    /// A line for the banner, set when Rawi did something the user should know.
    @Published public private(set) var note: String?

    private let source: TextSourcing
    private let settings: () -> ReadingSettings
    /// Taken at the start of each read and on stop. A read whose token is out of
    /// date when its text arrives has been stopped or replaced, and drops out.
    private var generation = 0
    /// Dictation can begin while the page is still loading; remember it so the
    /// read starts paused instead of talking over the user.
    private var isDictating = false
    /// The page read in flight. Cancelled by stop and by a newer read, so the
    /// clipboard fallback stops before posting its next keystroke.
    private var loadTask: Task<PageText, Error>?

    public static let noAccessibilityNote = "Highlight only. Without Accessibility, Rawi can’t see the rest "
        + "of the page. Allow it and Rawi reads on from your highlight."
    public static let pageUnreadableNote = "Highlight only. Rawi couldn’t read the rest of the page."
    public static let servicesOffMessage = "Read with Rawi is turned off on the Reading screen."

    public init(engine: SpeechEngine, source: TextSourcing,
                settings: @escaping () -> ReadingSettings) {
        self.source = source
        self.settings = settings
        self.session = ReadingSession(engine: engine) { language in
            let s = settings()
            let preferred = language == .arabic ? s.arabicVoice : s.englishVoice
            return VoiceChooser.choose(language: language, preferred: preferred, from: engine.voices)
        }
        applySpeed()
    }

    private func applySpeed() {
        let s = settings().speed
        let range = ReadingSettings.speedRange
        session.speed = s.isNaN ? 1 : min(max(s, range.lowerBound), range.upperBound)
    }

    /// Starts the session, then honours dictation that began while loading.
    private func startSession(plan: ReadingPlan, from sentence: Int, through last: Int?) {
        session.start(plan: plan, from: sentence, through: last)
        if case .failed = session.state { note = nil }
        if isDictating { session.setDictating(true) }
    }

    /// Starts where the page starter says. A highlight that isn't on the page is
    /// read on its own, in its own language, never the page's first sentence.
    private func startSession(page plan: ReadingPlan, at start: PageStart) {
        if let text = start.highlightText {
            startSession(plan: ReadingPlan.make(text: text), from: 0, through: nil)
        } else {
            startSession(plan: plan, from: start.sentence,
                         through: start.onlyHighlight ? (start.last ?? start.sentence) : nil)
        }
    }

    /// Reads the page in a task of its own, so stop and a newer read can cancel it.
    private func loadPage() async throws -> PageText {
        loadTask?.cancel()
        let task = Task { try await self.source.readPage() }
        loadTask = task
        defer { if loadTask == task { loadTask = nil } }
        return try await task.value
    }

    /// The shortcut: pause or resume a read in progress, otherwise start one.
    public func toggleOrRead() async {
        switch session.state {
        case .reading, .paused, .pausedForDictation: session.togglePause()
        case .loading: stop()
        default: await readPage()
        }
    }

    public func readPage() async {
        note = nil
        applySpeed()
        generation += 1
        let token = generation
        session.begin()
        do {
            let page = try await loadPage()
            guard token == generation else { return }
            let plan = ReadingPlan.make(text: page.text)
            let start = PageStarter.start(page: page, plan: plan, mode: settings().highlight)
            note = start.note
            startSession(page: plan, at: start)
        } catch is CancellationError {
            if token == generation { session.stop() }
        } catch {
            guard token == generation else { return }
            switch error {
            case TextSourceError.noAccessibility: session.fail(.noAccessibility)
            case TextSourceError.nothing: session.fail(.nothingToRead)
            default: session.fail(.engine(error.localizedDescription))
            }
        }
    }

    /// Right-click, Services, Read with Rawi. The text arrives from the system, so
    /// it works without Accessibility. When the page can be read and holds the
    /// highlight, Rawi continues from it to the end.
    public func readSelection(_ text: String) async {
        note = nil
        applySpeed()
        generation += 1
        let token = generation
        session.begin()
        var page: PageText?
        var failure: Error?
        do { page = try await loadPage() } catch { failure = error }
        guard token == generation else { return }
        if let page, HighlightLocator.locate(text, in: page.text, hint: nil) != nil {
            let withHighlight = PageText(text: page.text, highlight: text, highlightHint: nil)
            let plan = ReadingPlan.make(text: page.text)
            let start = PageStarter.start(page: withHighlight, plan: plan, mode: settings().highlight)
            note = start.note
            startSession(page: plan, at: start)
            return
        }
        // Say why only the highlight: missing permission is fixable, anything else isn't.
        note = (failure as? TextSourceError) == .noAccessibility
            ? Self.noAccessibilityNote : Self.pageUnreadableNote
        startSession(plan: ReadingPlan.make(text: text), from: 0, through: nil)
    }

    /// Services was used while its switch is off. Say so in Rawi's own banner
    /// rather than as a system error, without cutting off a read in progress.
    public func servicesTurnedOff() {
        switch session.state {
        case .loading, .reading, .paused, .pausedForDictation: note = Self.servicesOffMessage
        case .idle, .finished, .failed: session.fail(.engine(Self.servicesOffMessage))
        }
    }

    public func stop() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        note = nil
        session.stop()
    }

    public func setDictating(_ on: Bool) {
        guard settings().pauseWhileDictating || !on else { return }
        isDictating = on
        session.setDictating(on)
    }
}

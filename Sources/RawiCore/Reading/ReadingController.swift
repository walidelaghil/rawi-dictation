import Foundation

@MainActor
public final class ReadingController: ObservableObject {
    public let session: ReadingSession
    /// A line for the banner, set when Rawi did something the user should know.
    @Published public private(set) var note: String?

    private let source: TextSourcing
    private let settings: () -> ReadingSettings

    /// The speeds the engine supports.
    static let speedRange: ClosedRange<Double> = 0.75...3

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
        session.speed = min(max(s, Self.speedRange.lowerBound), Self.speedRange.upperBound)
    }

    /// The shortcut: pause or resume a read in progress, otherwise start one.
    public func toggleOrRead() async {
        switch session.state {
        case .reading, .paused, .pausedForDictation: session.togglePause()
        case .loading: break
        default: await readPage()
        }
    }

    public func readPage() async {
        note = nil
        applySpeed()
        session.begin()
        do {
            let page = try await source.readPage()
            let plan = ReadingPlan.make(text: page.text)
            let start = PageStarter.start(page: page, plan: plan, mode: settings().highlight)
            note = start.note
            session.start(plan: plan, from: start.sentence, onlyThat: start.onlyHighlight)
        } catch TextSourceError.noAccessibility {
            session.fail(.noAccessibility)
        } catch {
            session.fail(.nothingToRead)
        }
    }

    /// Right-click, Services, Read with Rawi. The text arrives from the system, so
    /// it works without Accessibility. When the page can be read and holds the
    /// highlight, Rawi continues from it to the end.
    public func readSelection(_ text: String) async {
        note = nil
        applySpeed()
        session.begin()
        if let page = try? await source.readPage(),
           HighlightLocator.locate(text, in: page.text, hint: nil) != nil {
            let withHighlight = PageText(text: page.text, highlight: text, highlightHint: nil)
            let plan = ReadingPlan.make(text: page.text)
            let start = PageStarter.start(page: withHighlight, plan: plan, mode: settings().highlight)
            note = start.note
            session.start(plan: plan, from: start.sentence, onlyThat: start.onlyHighlight)
            return
        }
        note = "Highlight only. Without Accessibility, Rawi can’t see the rest of the page. "
            + "Allow it and Rawi reads on from your highlight."
        session.start(plan: ReadingPlan.make(text: text), from: 0, onlyThat: false)
    }

    public func stop() { note = nil; session.stop() }

    public func setDictating(_ on: Bool) {
        guard settings().pauseWhileDictating || !on else { return }
        session.setDictating(on)
    }
}

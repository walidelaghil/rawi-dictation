import Testing
@testable import RawiCore

@MainActor
final class FakeSource: TextSourcing {
    var result: Result<PageText, TextSourceError>
    init(_ result: Result<PageText, TextSourceError>) { self.result = result }
    func readPage() async throws -> PageText { try result.get() }
}

@MainActor
@Suite("Reading controller") struct ReadingControllerTests {
    func make(_ result: Result<PageText, TextSourceError>,
              settings: ReadingSettings = ReadingSettings()) -> (ReadingController, FakeSpeechEngine) {
        let engine = FakeSpeechEngine()
        let controller = ReadingController(engine: engine, source: FakeSource(result)) { settings }
        return (controller, engine)
    }

    @Test("reads the page from the top when nothing is highlighted") func top() async {
        let (c, e) = make(.success(PageText(text: "One. Two.", highlight: nil, highlightHint: nil)))
        await c.readPage(); await settle()
        #expect(e.spoken == ["One."])
    }

    @Test("starts at the highlight and reads on") func highlight() async {
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: "Two.", highlightHint: nil)))
        await c.readPage(); await settle()
        #expect(e.spoken == ["Two."])
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three."])
    }

    @Test("without Accessibility it says so") func noAccess() async {
        let (c, _) = make(.failure(.noAccessibility))
        await c.readPage()
        #expect(c.session.state == .failed(.noAccessibility))
    }

    @Test("an empty page is nothing to read") func nothing() async {
        let (c, _) = make(.failure(.nothing))
        await c.readPage()
        #expect(c.session.state == .failed(.nothingToRead))
    }

    @Test("the shortcut pauses a reader that is reading and resumes it") func toggle() async {
        let (c, _) = make(.success(PageText(text: "One. Two.", highlight: nil, highlightHint: nil)))
        await c.toggleOrRead(); await settle()
        await c.toggleOrRead()
        #expect(c.session.state == .paused)
        await c.toggleOrRead()
        #expect(c.session.state == .reading)
    }

    @Test("a Services highlight reads just that text when the page can't be read") func services() async {
        let (c, e) = make(.failure(.noAccessibility))
        await c.readSelection("Only this."); await settle()
        #expect(e.spoken == ["Only this."])
        #expect(c.note == "Highlight only. Without Accessibility, Rawi can’t see the rest of the page. Allow it and Rawi reads on from your highlight.")
    }

    @Test("a Services highlight reads just that text when the page can't be read for any reason") func servicesNothing() async {
        let (c, e) = make(.failure(.nothing))
        await c.readSelection("Only this."); await settle()
        #expect(e.spoken == ["Only this."])
        #expect(c.note != nil)
    }

    @Test("a Services highlight that is not on the page reads just that text") func servicesOffPage() async {
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: nil, highlightHint: nil)))
        await c.readSelection("Elsewhere."); await settle()
        #expect(e.spoken == ["Elsewhere."])
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Elsewhere."])
        #expect(c.note != nil)
    }

    @Test("a Services highlight continues to the end when the page can be read") func servicesContinues() async {
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: nil, highlightHint: nil)))
        await c.readSelection("Two."); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three."])
    }

    @Test("a Services highlight respects only-that") func servicesOnly() async {
        var s = ReadingSettings(); s.highlight = .only
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: nil, highlightHint: nil)), settings: s)
        await c.readSelection("Two."); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two."])
        #expect(c.session.state == .finished)
    }

    @Test("settings choose only-that for a highlight") func onlyMode() async {
        var s = ReadingSettings(); s.highlight = .only
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: "Two.", highlightHint: nil)), settings: s)
        await c.readPage(); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two."])
        #expect(c.session.state == .finished)
    }

    @Test("speed from settings is kept inside the supported range") func speedClamped() async {
        var fast = ReadingSettings(); fast.speed = 10
        let (c1, e1) = make(.success(PageText(text: "One.", highlight: nil, highlightHint: nil)), settings: fast)
        #expect(c1.session.speed == 3)
        await c1.readPage(); await settle()
        #expect(e1.speeds == [3])

        var slow = ReadingSettings(); slow.speed = 0.1
        let (c2, e2) = make(.failure(.noAccessibility), settings: slow)
        #expect(c2.session.speed == 0.75)
        await c2.readSelection("Only this."); await settle()
        #expect(e2.speeds == [0.75])
    }
}

import Foundation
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
        // Accessibility is there; it is the page that couldn't be read.
        #expect(c.note == "Highlight only. Rawi couldn’t read the rest of the page.")
    }

    @Test("a Services highlight that is not on the page reads just that text") func servicesOffPage() async {
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: nil, highlightHint: nil)))
        await c.readSelection("Elsewhere."); await settle()
        #expect(e.spoken == ["Elsewhere."])
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Elsewhere."])
        #expect(c.note == "Highlight only. Rawi couldn’t read the rest of the page.")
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

    // MARK: - Stale results, cancellation, errors, dictation

    func makeGated(settings: ReadingSettings = ReadingSettings()) -> (ReadingController, FakeSpeechEngine, GatedSource) {
        let engine = FakeSpeechEngine()
        let source = GatedSource()
        let controller = ReadingController(engine: engine, source: source) { settings }
        return (controller, engine, source)
    }
    func page(_ text: String) -> PageText { PageText(text: text, highlight: nil, highlightHint: nil) }

    @Test("stop during loading wins over the late result") func stopWhileLoading() async {
        let (c, e, src) = makeGated()
        let read = Task { await c.readPage() }
        await settle()
        #expect(c.session.state == .loading)
        c.stop()
        src.release(0, .success(page("One. Two.")))
        await read.value; await settle()
        #expect(c.session.state == .idle)
        #expect(e.spoken.isEmpty)
        #expect(c.note == nil)
    }

    @Test("stop during a Services read wins over the late result") func stopWhileLoadingSelection() async {
        let (c, e, src) = makeGated()
        let read = Task { await c.readSelection("Two.") }
        await settle()
        c.stop()
        src.release(0, .success(page("One. Two. Three.")))
        await read.value; await settle()
        #expect(c.session.state == .idle)
        #expect(e.spoken.isEmpty)
        #expect(c.note == nil)
    }

    @Test("with two overlapping reads only the newer one is spoken") func overlapping() async {
        let (c, e, src) = makeGated()
        let first = Task { await c.readPage() }
        await settle()
        let second = Task { await c.readPage() }
        await settle()
        #expect(src.callCount == 2)
        src.release(1, .success(page("Newer.")))
        await second.value; await settle()
        src.release(0, .success(page("Older.")))
        await first.value; await settle()
        #expect(e.spoken == ["Newer."])
    }

    @Test("the shortcut during loading cancels the load") func shortcutCancelsLoading() async {
        let (c, e, src) = makeGated()
        let read = Task { await c.toggleOrRead() }
        await settle()
        #expect(c.session.state == .loading)
        await c.toggleOrRead()
        #expect(c.session.state == .idle)
        src.release(0, .success(page("One.")))
        await read.value; await settle()
        #expect(c.session.state == .idle)
        #expect(e.spoken.isEmpty)
    }

    @Test("a cancelled source returns quietly without a failure") func cancelled() async {
        let (c, e, src) = makeGated()
        let read = Task { await c.readPage() }
        await settle()
        src.release(0, .failure(CancellationError()))
        await read.value; await settle()
        #expect(c.session.state == .idle)
        #expect(e.spoken.isEmpty)
    }

    @Test("an unexpected source error is an engine failure, not nothing to read") func otherError() async {
        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        let (c, _, src) = makeGated()
        let read = Task { await c.readPage() }
        await settle()
        src.release(0, .failure(Boom()))
        await read.value
        #expect(c.session.state == .failed(.engine("boom")))
    }

    @Test("dictation turned on while loading pauses the read when it starts") func dictationWhileLoading() async {
        let (c, e, src) = makeGated()
        let read = Task { await c.readPage() }
        await settle()
        c.setDictating(true)
        src.release(0, .success(page("One. Two.")))
        await read.value; await settle()
        #expect(c.session.state == .pausedForDictation)
        #expect(e.paused)
        c.setDictating(false)
        #expect(c.session.state == .reading)
        #expect(!e.paused)
    }

    @Test("dictation while loading is ignored when the setting is off") func dictationWhileLoadingOff() async {
        var s = ReadingSettings(); s.pauseWhileDictating = false
        let (c, e, src) = makeGated(settings: s)
        let read = Task { await c.readPage() }
        await settle()
        c.setDictating(true)
        src.release(0, .success(page("One. Two.")))
        await read.value; await settle()
        #expect(c.session.state == .reading)
        #expect(!e.paused)
    }

    @Test("dictation pauses a read in progress and releases it") func dictationPauses() async {
        let (c, e) = make(.success(page("One. Two.")))
        await c.readPage(); await settle()
        c.setDictating(true)
        #expect(c.session.state == .pausedForDictation)
        #expect(e.paused)
        c.setDictating(false)
        #expect(c.session.state == .reading)
    }

    @Test("dictation does not pause when the setting is off") func dictationSettingOff() async {
        var s = ReadingSettings(); s.pauseWhileDictating = false
        let (c, _) = make(.success(page("One. Two.")), settings: s)
        await c.readPage(); await settle()
        c.setDictating(true)
        #expect(c.session.state == .reading)
    }

    @Test("dictation ending releases the pause even after the setting is turned off") func dictationReleaseAfterSettingOff() async {
        var s = ReadingSettings()
        let box = SettingsBox(s)
        let engine = FakeSpeechEngine()
        let c = ReadingController(engine: engine, source: FakeSource(.success(page("One. Two.")))) { box.value }
        await c.readPage(); await settle()
        c.setDictating(true)
        #expect(c.session.state == .pausedForDictation)
        s.pauseWhileDictating = false
        box.value = s
        c.setDictating(false)
        #expect(c.session.state == .reading)
    }

    @Test("a failed read does not keep the highlight-only note") func noteClearedOnFailure() async {
        let (c, _) = make(.failure(.noAccessibility))
        await c.readSelection("   ")
        #expect(c.session.state == .failed(.nothingToRead))
        #expect(c.note == nil)
    }

    @Test("stop clears the note") func stopClearsNote() async {
        let (c, _) = make(.failure(.noAccessibility))
        await c.readSelection("Only this."); await settle()
        #expect(c.note != nil)
        c.stop()
        #expect(c.note == nil)
        #expect(c.session.state == .idle)
    }

    @Test("a NaN speed falls back to normal speed") func nanSpeed() async {
        var s = ReadingSettings(); s.speed = .nan
        let (c, _) = make(.failure(.nothing), settings: s)
        #expect(c.session.speed == 1)
    }

    // MARK: - Highlights not on the page, whole highlights

    @Test("a highlight Rawi can't find on the page is what gets read, not the page") func highlightNotFound() async {
        let (c, e) = make(.success(PageText(text: "Alpha one. Beta two.", highlight: "Elsewhere text.",
                                            highlightHint: nil)))
        await c.readPage(); await settle()
        #expect(e.spoken == ["Elsewhere text."])
        e.finishCurrent(); await settle()
        #expect(c.session.state == .finished)
        #expect(c.note == PageStarter.notFoundNote)
    }

    @Test("an Arabic highlight not on an English page is read in Arabic") func arabicHighlightNotFound() async {
        let (c, e) = make(.success(PageText(text: "Alpha one. Beta two.", highlight: "مرحبا بكم جميعا.",
                                            highlightHint: nil)))
        await c.readPage(); await settle()
        #expect(e.spoken == ["مرحبا بكم جميعا."])
        #expect(e.voicesUsed.map(\.language) == [.arabic])
    }

    @Test("'only itself' reads every sentence of the highlight, then stops") func onlyWholeHighlight() async {
        var s = ReadingSettings(); s.highlight = .only
        let (c, e) = make(.success(PageText(text: "One. Two. Three. Four.", highlight: "Two. Three.",
                                            highlightHint: nil)), settings: s)
        await c.readPage(); await settle()
        e.finishCurrent(); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three."])
        #expect(c.session.state == .finished)
    }

    @Test("a Services highlight in 'only itself' reads all of it") func servicesOnlyWhole() async {
        var s = ReadingSettings(); s.highlight = .only
        let (c, e) = make(.success(PageText(text: "One. Two. Three. Four.", highlight: nil, highlightHint: nil)),
                          settings: s)
        await c.readSelection("Two. Three."); await settle()
        e.finishCurrent(); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three."])
        #expect(c.session.state == .finished)
    }

    // MARK: - Cancelling the page read itself

    @Test("stop while getting the page cancels the source's work") func stopCancelsSource() async {
        let (c, _, src) = makeGated()
        let read = Task { await c.readPage() }
        await settle()
        c.stop()
        src.release(0, .success(page("One.")))
        await read.value
        #expect(src.cancelledAtRelease == [true])
    }

    @Test("the shortcut while getting the page cancels the source's work") func shortcutCancelsSource() async {
        let (c, _, src) = makeGated()
        let read = Task { await c.toggleOrRead() }
        await settle()
        await c.toggleOrRead()
        src.release(0, .success(page("One.")))
        await read.value
        #expect(src.cancelledAtRelease == [true])
    }

    @Test("a new read cancels the one still getting the page") func newReadCancelsOld() async {
        let (c, e, src) = makeGated()
        let first = Task { await c.readPage() }
        await settle()
        let second = Task { await c.readPage() }
        await settle()
        src.release(0, .success(page("Older.")))
        await first.value
        src.release(1, .success(page("Newer.")))
        await second.value; await settle()
        #expect(src.cancelledAtRelease == [true, false])
        #expect(e.spoken == ["Newer."])
    }

    @Test("a Services read that is stopped cancels the source's work") func stopCancelsSelection() async {
        let (c, _, src) = makeGated()
        let read = Task { await c.readSelection("Two.") }
        await settle()
        c.stop()
        src.release(0, .success(page("One. Two.")))
        await read.value
        #expect(src.cancelledAtRelease == [true])
    }

    // MARK: - Arabic voices

    @Test("an Arabic page is read with the Arabic voice") func arabicVoice() async {
        let (c, e) = make(.success(page("مرحبا بكم. هذه صفحة عربية.")))
        await c.readPage(); await settle()
        #expect(e.spoken == ["مرحبا بكم."])
        #expect(e.voicesUsed.map(\.id) == ["majed"])
    }

    @Test("an Arabic page with only English voices fails, it is never read in English") func arabicNoVoice() async {
        let engine = FakeSpeechEngine()
        engine.voices = engine.voices.filter { $0.language == .english }
        let c = ReadingController(engine: engine, source: FakeSource(.success(page("مرحبا بكم.")))) {
            ReadingSettings()
        }
        await c.readPage(); await settle()
        #expect(c.session.state == .failed(.noVoice(.arabic)))
        #expect(engine.spoken.isEmpty)
    }

    // MARK: - Services turned off

    @Test("Services turned off says so in Rawi when nothing is being read") func servicesOffIdle() {
        let (c, _) = make(.success(page("One.")))
        c.servicesTurnedOff()
        #expect(c.session.state == .failed(.engine(ReadingController.servicesOffMessage)))
    }

    @Test("Services turned off during a read leaves the read alone and adds a note") func servicesOffReading() async {
        let (c, e) = make(.success(page("One. Two.")))
        await c.readPage(); await settle()
        c.servicesTurnedOff()
        #expect(c.session.state == .reading)
        #expect(c.note == ReadingController.servicesOffMessage)
        #expect(e.spoken == ["One."])
    }
}

@MainActor
final class SettingsBox { var value: ReadingSettings; init(_ v: ReadingSettings) { value = v } }

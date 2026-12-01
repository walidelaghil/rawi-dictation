# Read aloud (text to speech) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rawi reads the page, or a highlight and everything after it, aloud in any app, in a human voice, from a floating icon, a shortcut, or right-click Services.

**Architecture:** A new `Reading/` folder in `RawiCore`. Pure logic (`ReadingPlan`, `HighlightLocator`, `VoiceChooser`) is tested first. A `SpeechEngine` protocol sits under a `ReadingSession` state machine; `AppleSpeechEngine` is the floor, `KokoroEngine` (an external CLI, like `whisper-cli`) is the natural English voice if the spike passes. UI is a non-activating floating icon panel, a banner, an optional panel, and a `Reading` screen in the main window. Wiring lives in `AppDelegate`.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI + AppKit, AVFoundation (`AVSpeechSynthesizer`), Carbon hotkeys, Accessibility API, Swift Testing (`import Testing`). No new package dependencies.

**Spec:** `docs/superpowers/specs/2026-12-01-text-to-speech-design.md`. Canvas: https://claude.ai/artifact/QWFSrwp3qdkNhiW1QipwnG

## Global Constraints

- Arabic stays Arabic: never translate, never drop a language. English natural voices are never used for Arabic.
- Documents are Arabic or English, never mixed within one document. Language is detected once per read with `ScriptDetector`.
- Reading uses no network. Voices run on this Mac.
- Tests first: write the failing test, watch it fail, then implement (CLAUDE.md).
- Real documents beat synthetic text: Task 13 runs on a real PDF, web page, text editor and an Arabic page before anything is called done.
- No new package dependencies. Natural voice is an opt-in download of about 300 MB; Apple voices read until it is installed.
- Default shortcut `ctrl+option+r`, a Carbon hotkey (no permission needed). Esc stops reading and is never swallowed.
- Brand colour is saffron `#E0A039`. Icon and strip are always dark (`RawiColors.pill`). Reading state is saffron; paused-for-dictation is `muted`; finished is `verdigris`; needs-you is `clay`.
- Radii: `Radius.surface` 12, `Radius.control` 9. Type: `TypeScale`. Never hardcode colours; use `RawiColors`.
- Build: `swift build`. Test: `swift test --filter <Suite>`; full run `swift test`.

## File Structure

Create:
- `Sources/RawiCore/Reading/ReadingPlan.swift` — sentence/paragraph split, language, offsets.
- `Sources/RawiCore/Reading/HighlightLocator.swift` — where a highlight sits in the page text.
- `Sources/RawiCore/Reading/SpeechEngine.swift` — `SpeechVoice`, `SpeechOutcome`, `SpeechEngine`, `VoiceChooser`.
- `Sources/RawiCore/Reading/AppleSpeechEngine.swift` — `AVSpeechSynthesizer` engine.
- `Sources/RawiCore/Reading/ReadingSession.swift` — state machine.
- `Sources/RawiCore/Reading/TextSource.swift` — `PageText`, `TextSourcing`, `SystemTextSource` (Accessibility, then clipboard).
- `Sources/RawiCore/Reading/ReadingController.swift` — glue: trigger → text → plan → session; failures.
- `Sources/RawiCore/Reading/KokoroEngine.swift` — CLI engine and `FallbackSpeechEngine` (Task 12, after the spike).
- `Sources/RawiCore/UI/ReadingIconWindow.swift` — floating panel hosting the icon, strip, banner.
- `Sources/RawiCore/UI/ReadingIconView.swift` — SwiftUI icon, strip, banner.
- `Sources/RawiCore/UI/ReadingPanelView.swift` — optional navigator panel.
- `Sources/RawiCore/UI/ReadingView.swift` — the `Reading` screen.
- `Tests/RawiTests/ReadingPlanTests.swift`, `HighlightLocatorTests.swift`, `ReadingConfigTests.swift`, `VoiceChooserTests.swift`, `ReadingSessionTests.swift`, `ReadingScreenTests.swift`, `ReadingFakes.swift`.
- `docs/superpowers/spikes/2026-12-01-kokoro-spike.md` — spike result.

Modify:
- `Sources/RawiCore/Config/Config.swift` — `readHotkey`, `reading`.
- `Sources/RawiCore/UI/SettingsView.swift` — `Key.read`.
- `Sources/RawiCore/UI/MainWindow.swift` — `Screen.reading`, rail, switch, `ReadingViewModel`.
- `Sources/Rawi/AppDelegate.swift` — hotkey, Services, dictation pause, cancel.
- `Resources/Info.plist` — `NSServices`.

---

### Task 1: Spike — can Kokoro run here, and does it sound right?

This is a gate. If it fails, skip Task 12 and ship Apple-only; every other task is unaffected.

**Files:**
- Create: `docs/superpowers/spikes/2026-12-01-kokoro-spike.md`

- [ ] **Step 1: Listen to the Apple voices first (the floor)**

```bash
say -v '?' | grep -E "en_US|en_GB|ar_" | head -40
say -v Ava "The first goal is to simplify the first-run experience for new users." -o /tmp/rawi-ava.aiff && afplay /tmp/rawi-ava.aiff
say -v Majed "هذا ملخص قصير لما اتفقنا عليه في اجتماع التخطيط." -o /tmp/rawi-ar.aiff && afplay /tmp/rawi-ar.aiff
```
Expected: voices play. If `Ava` or `Majed` is missing, note the installed names; they go into the spike doc (Arabic voices are named in the `say -v '?'` listing).

- [ ] **Step 2: Try the natural voice as a command-line tool**

Rawi already shells out to `whisper-cli` (see `ToolBinary`). The same pattern fits Kokoro. Try each route until one produces a WAV; stop at the first that works:

```bash
python3 -m venv /tmp/kokoro-spike && source /tmp/kokoro-spike/bin/activate
pip install kokoro-onnx soundfile
python - <<'PY'
from kokoro_onnx import Kokoro
import soundfile as sf, urllib.request
base = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
for f in ("kokoro-v1.0.onnx", "voices-v1.0.bin"):
    urllib.request.urlretrieve(base + f, "/tmp/" + f)
k = Kokoro("/tmp/kokoro-v1.0.onnx", "/tmp/voices-v1.0.bin")
for v in ("af_heart", "af_bella", "am_michael", "bf_emma"):
    samples, rate = k.create("The first goal is to simplify the first-run experience for new users.", voice=v, speed=1.0, lang="en-us")
    sf.write(f"/tmp/rawi-kokoro-{v}.wav", samples, rate)
PY
for f in /tmp/rawi-kokoro-*.wav; do echo $f; afplay $f; done
```
Expected: four WAVs play. If the package or model URL has moved, search for the current `kokoro-onnx` or `sherpa-onnx` instructions and note what you used in the spike doc. If nothing runs on this Mac, record that and stop.

- [ ] **Step 3: Measure**

```bash
time python - <<'PY'
from kokoro_onnx import Kokoro
k = Kokoro("/tmp/kokoro-v1.0.onnx", "/tmp/voices-v1.0.bin")
import time; t=time.time()
k.create("After that, we will review the messages shown when something goes wrong, and make them clearer and shorter.", voice="af_heart", speed=1.0, lang="en-us")
print("one sentence:", round(time.time()-t, 2), "s")
PY
du -sh /tmp/kokoro-v1.0.onnx /tmp/voices-v1.0.bin
```
Expected: one sentence synthesises in well under the time it takes to speak it (about 4 s of audio). Note seconds and disk size.

- [ ] **Step 4: Write the decision**

Create `docs/superpowers/spikes/2026-12-01-kokoro-spike.md` with: what ran (exact commands), synthesis time per sentence, disk size, which of Heart / Bella / Michael / Emma sounded best to the user, which Apple voices exist for English and Arabic, and a line `Decision: natural voice = Kokoro via <tool>` or `Decision: Apple-only for version one`. Ask the user to listen and choose the voice names that replace the placeholders on the canvas.

- [ ] **Step 5: Commit**

```bash
git add docs/superpowers/spikes/2026-12-01-kokoro-spike.md
git commit -m "docs: kokoro spike result"
```

---

### Task 2: ReadingPlan — split a page into sentences

**Files:**
- Create: `Sources/RawiCore/Reading/ReadingPlan.swift`
- Test: `Tests/RawiTests/ReadingPlanTests.swift`

**Interfaces:**
- Produces:
  - `public enum ReadingLanguage: String, Sendable, Equatable, Codable { case english, arabic }`
  - `public struct ReadingSentence: Equatable, Sendable { public let text: String; public let paragraph: Int; public let range: Range<Int> }` (`range` is in `Character` offsets of the source text)
  - `public struct ReadingPlan: Equatable, Sendable { public let language: ReadingLanguage; public let sentences: [ReadingSentence]; public static func make(text: String) -> ReadingPlan; public func sentenceIndex(atOrAfter offset: Int) -> Int?; public func firstSentence(ofParagraph p: Int) -> Int?; public var paragraphCount: Int }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import RawiCore

@Suite("Reading plan") struct ReadingPlanTests {
    @Test("splits English sentences and trims them") func english() {
        let plan = ReadingPlan.make(text: "First one. Second one!  Third one?")
        #expect(plan.sentences.map(\.text) == ["First one.", "Second one!", "Third one?"])
        #expect(plan.language == .english)
    }

    @Test("a decimal or an abbreviation-style dot is not a sentence end") func decimals() {
        let plan = ReadingPlan.make(text: "Pi is 3.14 today. Next.")
        #expect(plan.sentences.map(\.text) == ["Pi is 3.14 today.", "Next."])
    }

    @Test("newlines end a sentence and start a paragraph") func paragraphs() {
        let plan = ReadingPlan.make(text: "One. Two.\n\nThree.\nFour.")
        #expect(plan.sentences.map(\.paragraph) == [0, 0, 1, 2])
        #expect(plan.paragraphCount == 3)
        #expect(plan.firstSentence(ofParagraph: 1) == 2)
    }

    @Test("a line with no final dot is still a sentence") func noTerminator() {
        let plan = ReadingPlan.make(text: "Heading\nBody text here.")
        #expect(plan.sentences.map(\.text) == ["Heading", "Body text here."])
    }

    @Test("Arabic question mark and Arabic text are detected") func arabic() {
        let plan = ReadingPlan.make(text: "هل نلتقي غدا؟ نعم، بعد الظهر.")
        #expect(plan.language == .arabic)
        #expect(plan.sentences.count == 2)
    }

    @Test("ranges point back into the source text") func ranges() {
        let text = "Alpha beta. Gamma delta."
        let plan = ReadingPlan.make(text: text)
        let chars = Array(text)
        for sentence in plan.sentences {
            #expect(String(chars[sentence.range]) == sentence.text)
        }
    }

    @Test("an offset finds its sentence, or the next one") func offsets() {
        let plan = ReadingPlan.make(text: "Alpha beta. Gamma delta.")
        #expect(plan.sentenceIndex(atOrAfter: 0) == 0)
        #expect(plan.sentenceIndex(atOrAfter: 14) == 1)
        #expect(plan.sentenceIndex(atOrAfter: 11) == 1)   // in the gap between them
        #expect(plan.sentenceIndex(atOrAfter: 500) == nil)
    }

    @Test("empty and whitespace-only text makes an empty plan") func empty() {
        #expect(ReadingPlan.make(text: "").sentences.isEmpty)
        #expect(ReadingPlan.make(text: " \n \n").sentences.isEmpty)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingPlanTests`
Expected: FAIL to compile — `ReadingPlan` is not defined.

- [ ] **Step 3: Implement**

```swift
import Foundation

public enum ReadingLanguage: String, Sendable, Equatable, Codable {
    case english, arabic
}

public struct ReadingSentence: Equatable, Sendable {
    public let text: String
    public let paragraph: Int
    /// `Character` offsets into the text the plan was made from.
    public let range: Range<Int>
}

/// A page, cut into the pieces Rawi reads one at a time.
///
/// Pure on purpose: where a read starts, what skip does and what the panel lists
/// are all decisions about this array, and they are testable without a speaker.
public struct ReadingPlan: Equatable, Sendable {
    public let language: ReadingLanguage
    public let sentences: [ReadingSentence]

    private static let terminators: Set<Character> = [".", "!", "?", "؟", "…", "۔", "؛"]
    private static let closers: Set<Character> = ["\"", "'", ")", "]", "”", "’", "»"]

    public var paragraphCount: Int { (sentences.last?.paragraph ?? -1) + 1 }

    public func firstSentence(ofParagraph p: Int) -> Int? {
        sentences.firstIndex { $0.paragraph == p }
    }

    /// The sentence a character offset falls in, or the next one when the offset
    /// sits in the space between two. Nil past the end.
    public func sentenceIndex(atOrAfter offset: Int) -> Int? {
        sentences.firstIndex { $0.range.upperBound > offset }
    }

    public static func make(text: String) -> ReadingPlan {
        let chars = Array(text)
        var sentences: [ReadingSentence] = []
        var paragraph = 0
        var start = 0

        func flush(end: Int) {
            var s = start, e = end
            while s < e, chars[s].isWhitespace { s += 1 }
            while e > s, chars[e - 1].isWhitespace { e -= 1 }
            if s < e {
                sentences.append(ReadingSentence(text: String(chars[s..<e]),
                                                 paragraph: paragraph, range: s..<e))
            }
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isNewline {
                flush(end: i)
                start = i + 1
                if let last = sentences.last, last.paragraph == paragraph { paragraph += 1 }
                i += 1
                continue
            }
            if terminators.contains(ch) {
                var j = i + 1
                while j < chars.count, closers.contains(chars[j]) { j += 1 }
                // "3.14" and "e.g.x" do not end a sentence: a terminator counts only
                // when whitespace or the end of the text follows it.
                if j == chars.count || chars[j].isWhitespace {
                    flush(end: j)
                    start = j
                    i = j
                    continue
                }
            }
            i += 1
        }
        flush(end: chars.count)

        let language: ReadingLanguage = ScriptDetector.detect(text) == .arabic ? .arabic : .english
        return ReadingPlan(language: language, sentences: sentences)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter ReadingPlanTests`
Expected: PASS, 8 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/ReadingPlan.swift Tests/RawiTests/ReadingPlanTests.swift
git commit -m "feat(reading): split a page into sentences and paragraphs"
```

---

### Task 3: HighlightLocator — where did the highlight start?

**Files:**
- Create: `Sources/RawiCore/Reading/HighlightLocator.swift`
- Test: `Tests/RawiTests/HighlightLocatorTests.swift`

**Interfaces:**
- Produces: `public struct HighlightMatch: Equatable, Sendable { public let offset: Int; public let ambiguous: Bool }` and `public enum HighlightLocator { public static func locate(_ highlight: String, in page: String, hint: Int?) -> HighlightMatch? }`. `hint` is a `Character` offset the app reported for the selection; when it points at the highlight text it wins.

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import RawiCore

@Suite("Highlight locator") struct HighlightLocatorTests {
    let page = "Intro line. Repeat me. Middle part. Repeat me. End."

    @Test("a unique highlight is found") func unique() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 23, ambiguous: false))
    }

    @Test("a repeated highlight with no hint takes the first and says so") func repeatedNoHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: nil)
        #expect(m == HighlightMatch(offset: 12, ambiguous: true))
    }

    @Test("the position the app reports settles a repeat") func repeatedHint() {
        let m = HighlightLocator.locate("Repeat me.", in: page, hint: 36)
        #expect(m == HighlightMatch(offset: 36, ambiguous: false))
    }

    @Test("a hint that does not point at the text is ignored") func badHint() {
        let m = HighlightLocator.locate("Middle part.", in: page, hint: 2)
        #expect(m == HighlightMatch(offset: 23, ambiguous: false))
    }

    @Test("surrounding whitespace in the highlight is ignored") func trims() {
        let m = HighlightLocator.locate("  Middle part.\n", in: page, hint: nil)
        #expect(m?.offset == 23)
    }

    @Test("a highlight that is not on the page is nil") func missing() {
        #expect(HighlightLocator.locate("Nowhere", in: page, hint: nil) == nil)
        #expect(HighlightLocator.locate("   ", in: page, hint: nil) == nil)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter HighlightLocatorTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

```swift
import Foundation

public struct HighlightMatch: Equatable, Sendable {
    public let offset: Int
    /// True when the same text appears more than once and nothing settled which.
    public let ambiguous: Bool
}

/// Finds a highlight inside the text of the page it came from.
///
/// The app tells Rawi the highlighted text, and sometimes where it sits. When it
/// says where, that wins; otherwise the first match does, and the player says so,
/// because reading from the wrong "Repeat me." without a word is the failure that
/// teaches people to distrust a read-aloud.
public enum HighlightLocator {
    public static func locate(_ highlight: String, in page: String, hint: Int?) -> HighlightMatch? {
        let needle = Array(highlight.trimmingCharacters(in: .whitespacesAndNewlines))
        let hay = Array(page)
        guard !needle.isEmpty, needle.count <= hay.count else { return nil }

        var hits: [Int] = []
        var i = 0
        while i + needle.count <= hay.count {
            if hay[i] == needle[0], Array(hay[i..<(i + needle.count)]) == needle { hits.append(i) }
            i += 1
        }
        guard let first = hits.first else { return nil }
        if let hint, hits.contains(hint) {
            return HighlightMatch(offset: hint, ambiguous: false)
        }
        return HighlightMatch(offset: first, ambiguous: hits.count > 1)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter HighlightLocatorTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/HighlightLocator.swift Tests/RawiTests/HighlightLocatorTests.swift
git commit -m "feat(reading): locate a highlight inside the page text"
```

---

### Task 4: Config — `readHotkey` and `ReadingSettings`

**Files:**
- Modify: `Sources/RawiCore/Config/Config.swift` (properties near line 242, `init(from:)` near line 306)
- Test: `Tests/RawiTests/ReadingConfigTests.swift`

**Interfaces:**
- Produces: `Config.readHotkey: String` (default `"ctrl+option+r"`), `Config.reading: ReadingSettings`, and
  `public struct ReadingSettings: Codable, Sendable, Equatable { public var speed: Double; public var skip: ReadingSkip; public var highlight: ReadingHighlightMode; public var iconEdge: ReadingIconEdge; public var showIcon: Bool; public var autoPanel: Bool; public var inAppHighlight: Bool; public var pauseWhileDictating: Bool; public var servicesItem: Bool; public var englishVoice: String; public var arabicVoice: String }` with enums `ReadingSkip { sentence, paragraph }`, `ReadingHighlightMode { toEnd, only }`, `ReadingIconEdge { left, right }` (all `String`-raw, `Codable`, `Sendable`).

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
import Foundation
@testable import RawiCore

@Suite("Reading settings") struct ReadingConfigTests {
    @Test("a config with no reading keys gets the defaults") func defaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(config.readHotkey == "ctrl+option+r")
        #expect(config.reading.speed == 1)
        #expect(config.reading.skip == .sentence)
        #expect(config.reading.highlight == .toEnd)
        #expect(config.reading.iconEdge == .right)
        #expect(config.reading.showIcon)
        #expect(!config.reading.autoPanel)
        #expect(config.reading.pauseWhileDictating)
    }

    @Test("a partial reading block keeps what it says and fills the rest") func partial() throws {
        let json = #"{"reading": {"speed": 1.5, "highlight": "only"}}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        #expect(config.reading.speed == 1.5)
        #expect(config.reading.highlight == .only)
        #expect(config.reading.showIcon)
    }

    @Test("it survives a round trip") func roundTrip() throws {
        var config = Config.default
        config.readHotkey = "ctrl+option+y"
        config.reading.iconEdge = .left
        config.reading.arabicVoice = "Majed"
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        #expect(back.readHotkey == "ctrl+option+y")
        #expect(back.reading.iconEdge == .left)
        #expect(back.reading.arabicVoice == "Majed")
    }

    @Test("a typo in a present value is loud") func typo() {
        let json = #"{"reading": {"skip": "chapter"}}"#
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        }
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingConfigTests`
Expected: FAIL to compile — `readHotkey` is not a member of `Config`.

- [ ] **Step 3: Implement**

Add above `public struct Config` in `Config.swift`:

```swift
public enum ReadingSkip: String, Codable, Sendable, Equatable { case sentence, paragraph }
public enum ReadingHighlightMode: String, Codable, Sendable, Equatable { case toEnd, only }
public enum ReadingIconEdge: String, Codable, Sendable, Equatable { case left, right }

public struct ReadingSettings: Codable, Sendable, Equatable {
    public var speed: Double = 1
    public var skip: ReadingSkip = .sentence
    public var highlight: ReadingHighlightMode = .toEnd
    public var iconEdge: ReadingIconEdge = .right
    public var showIcon = true
    public var autoPanel = false
    public var inAppHighlight = true
    public var pauseWhileDictating = true
    public var servicesItem = true
    /// A voice name as `SpeechVoice.name`. Empty means "the best one installed".
    public var englishVoice = ""
    public var arabicVoice = ""

    public init() {}

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReadingSettings()
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? d.speed
        skip = try c.decodeIfPresent(ReadingSkip.self, forKey: .skip) ?? d.skip
        highlight = try c.decodeIfPresent(ReadingHighlightMode.self, forKey: .highlight) ?? d.highlight
        iconEdge = try c.decodeIfPresent(ReadingIconEdge.self, forKey: .iconEdge) ?? d.iconEdge
        showIcon = try c.decodeIfPresent(Bool.self, forKey: .showIcon) ?? d.showIcon
        autoPanel = try c.decodeIfPresent(Bool.self, forKey: .autoPanel) ?? d.autoPanel
        inAppHighlight = try c.decodeIfPresent(Bool.self, forKey: .inAppHighlight) ?? d.inAppHighlight
        pauseWhileDictating = try c.decodeIfPresent(Bool.self, forKey: .pauseWhileDictating)
            ?? d.pauseWhileDictating
        servicesItem = try c.decodeIfPresent(Bool.self, forKey: .servicesItem) ?? d.servicesItem
        englishVoice = try c.decodeIfPresent(String.self, forKey: .englishVoice) ?? d.englishVoice
        arabicVoice = try c.decodeIfPresent(String.self, forKey: .arabicVoice) ?? d.arabicVoice
    }
}
```

In `struct Config`, after `commandHotkey`:

```swift
    /// Reads the page aloud. Carbon, like transform and command: no permission.
    public var readHotkey: String = "ctrl+option+r"
    public var reading = ReadingSettings()
```

In `init(from:)`, after the `commandHotkey` line:

```swift
        readHotkey = try c.decodeIfPresent(String.self, forKey: .readHotkey) ?? d.readHotkey
        reading = try c.decodeIfPresent(ReadingSettings.self, forKey: .reading) ?? d.reading
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter ReadingConfigTests && swift test --filter ConfigTests`
Expected: PASS (new suite and the existing config tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Config/Config.swift Tests/RawiTests/ReadingConfigTests.swift
git commit -m "feat(reading): readHotkey and reading settings in config"
```

---

### Task 5: Speech engine interface and voice choice

**Files:**
- Create: `Sources/RawiCore/Reading/SpeechEngine.swift`
- Test: `Tests/RawiTests/VoiceChooserTests.swift`, `Tests/RawiTests/ReadingFakes.swift`

**Interfaces:**
- Produces:
  - `public struct SpeechVoice: Equatable, Hashable, Sendable { public let id: String; public let name: String; public let language: ReadingLanguage; public let isNatural: Bool }`
  - `public enum SpeechOutcome: Sendable { case finished, stopped }`
  - `@MainActor public protocol SpeechEngine: AnyObject { var voices: [SpeechVoice] { get }; func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome; func prepare(_ text: String, voice: SpeechVoice); func pause(); func resume(); func stop() }` with a default no-op `prepare`.
  - `public enum VoiceChooser { public static func choose(language: ReadingLanguage, preferred: String, from voices: [SpeechVoice]) -> SpeechVoice? }`
  - Test double `FakeSpeechEngine` (in `ReadingFakes.swift`).

- [ ] **Step 1: Write the failing tests**

`Tests/RawiTests/ReadingFakes.swift`:

```swift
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
    private(set) var prepared: [String] = []
    private(set) var paused = false
    private(set) var stopCount = 0
    private var continuation: CheckedContinuation<SpeechOutcome, Never>?

    func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        spoken.append(text)
        speeds.append(speed)
        return await withCheckedContinuation { continuation = $0 }
    }
    func prepare(_ text: String, voice: SpeechVoice) { prepared.append(text) }
    func pause() { paused = true }
    func resume() { paused = false }
    func stop() {
        stopCount += 1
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
```

`Tests/RawiTests/VoiceChooserTests.swift`:

```swift
import Testing
@testable import RawiCore

@Suite("Voice chooser") struct VoiceChooserTests {
    let ava = SpeechVoice(id: "a", name: "Ava", language: .english, isNatural: false)
    let samantha = SpeechVoice(id: "s", name: "Samantha", language: .english, isNatural: false)
    let heart = SpeechVoice(id: "h", name: "Heart", language: .english, isNatural: true)
    let majed = SpeechVoice(id: "m", name: "Majed", language: .arabic, isNatural: false)
    let laila = SpeechVoice(id: "l", name: "Laila", language: .arabic, isNatural: false)

    @Test("the voice you picked wins when it is installed") func preferred() {
        let v = VoiceChooser.choose(language: .english, preferred: "Samantha", from: [ava, samantha, heart])
        #expect(v == samantha)
    }

    @Test("with no preference English uses a natural voice if installed") func naturalFirst() {
        let v = VoiceChooser.choose(language: .english, preferred: "", from: [ava, heart])
        #expect(v == heart)
    }

    @Test("with no natural voice English falls back to an Apple voice") func appleFloor() {
        let v = VoiceChooser.choose(language: .english, preferred: "", from: [ava, majed])
        #expect(v == ava)
    }

    @Test("a preference that is gone falls back instead of failing") func goneVoice() {
        let v = VoiceChooser.choose(language: .english, preferred: "Heart", from: [ava])
        #expect(v == ava)
    }

    @Test("Arabic never gets an English voice, even a natural one") func arabicOnly() {
        let v = VoiceChooser.choose(language: .arabic, preferred: "Heart", from: [heart, ava, laila])
        #expect(v == laila)
    }

    @Test("no voice for the language is nil") func none() {
        #expect(VoiceChooser.choose(language: .arabic, preferred: "", from: [ava, heart]) == nil)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter VoiceChooserTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

```swift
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
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter VoiceChooserTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/SpeechEngine.swift Tests/RawiTests/VoiceChooserTests.swift Tests/RawiTests/ReadingFakes.swift
git commit -m "feat(reading): speech engine interface and voice choice"
```

---

### Task 6: ReadingSession — the state machine

**Files:**
- Create: `Sources/RawiCore/Reading/ReadingSession.swift`
- Test: `Tests/RawiTests/ReadingSessionTests.swift`

**Interfaces:**
- Consumes: `ReadingPlan`, `SpeechEngine`, `SpeechVoice`, `VoiceChooser` (Tasks 2, 5).
- Produces:
  - `public enum ReadingFailure: Equatable, Sendable { case noAccessibility, nothingToRead, noVoice(ReadingLanguage), engine(String) }`
  - `public enum ReadingState: Equatable, Sendable { case idle, loading, reading, paused, pausedForDictation, finished, failed(ReadingFailure) }`
  - `@MainActor public final class ReadingSession: ObservableObject` with `@Published private(set) var state`, `plan: ReadingPlan?`, `queue: [Int]`, `position: Int`, `@Published var speed: Double`; `var currentSentence: Int?`; `init(engine: SpeechEngine, voiceFor: @escaping (ReadingLanguage) -> SpeechVoice?)`; `func begin()` (state `.loading`), `func fail(_ f: ReadingFailure)`, `func start(plan: ReadingPlan, from sentence: Int, onlyThat: Bool)`, `func togglePause()`, `func next(unit: ReadingSkip)`, `func previous(unit: ReadingSkip)`, `func jump(toSentence: Int)`, `func setDictating(_ on: Bool)`, `func stop()`.

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import RawiCore

@MainActor
@Suite("Reading session") struct ReadingSessionTests {
    let text = "One. Two. Three.\n\nFour. Five."
    func make() -> (ReadingSession, FakeSpeechEngine, ReadingPlan) {
        let engine = FakeSpeechEngine()
        let session = ReadingSession(engine: engine) { language in
            engine.voices.first { $0.language == language }
        }
        return (session, engine, ReadingPlan.make(text: text))
    }

    @Test("it reads sentence after sentence and then finishes") func readsThrough() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        #expect(s.state == .reading)
        #expect(e.spoken == ["Four."])
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Four.", "Five."])
        e.finishCurrent(); await settle()
        #expect(s.state == .finished)
    }

    @Test("only-that reads one sentence and stops") func onlyThat() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 1, onlyThat: true)
        await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two."])
        #expect(s.state == .finished)
    }

    @Test("starting from a sentence reads that one first and prepares the next") func prepareAhead() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 2, onlyThat: false)
        await settle()
        #expect(e.spoken == ["Three."])
        #expect(e.prepared == ["Four."])
    }

    @Test("pause holds the engine and resume continues") func pauseResume() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        #expect(s.state == .paused)
        #expect(e.paused)
        s.togglePause()
        #expect(s.state == .reading)
        #expect(!e.paused)
    }

    @Test("next skips a sentence and previous goes back") func skip() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 1, onlyThat: false)
        await settle()
        s.next(unit: .sentence); await settle()
        #expect(e.spoken.last == "Three.")
        s.previous(unit: .sentence); await settle()
        #expect(e.spoken.last == "Two.")
    }

    @Test("next by paragraph lands on the first sentence of the next paragraph") func skipParagraph() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.next(unit: .paragraph); await settle()
        #expect(e.spoken.last == "Four.")
    }

    @Test("jumping outside the queue re-queues from there to the end") func jumpOutside() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 3, onlyThat: false)
        await settle()
        s.jump(toSentence: 0); await settle()
        #expect(e.spoken.last == "One.")
        #expect(s.queue == [0, 1, 2, 3, 4])
    }

    @Test("dictation pauses the reader and resumes it after") func dictation() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.setDictating(true)
        #expect(s.state == .pausedForDictation)
        #expect(e.paused)
        s.setDictating(false)
        #expect(s.state == .reading)
        #expect(!e.paused)
    }

    @Test("dictation does not wake a reader the user paused") func dictationRespectsPause() async {
        let (s, _, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.togglePause()
        s.setDictating(true); s.setDictating(false)
        #expect(s.state == .paused)
    }

    @Test("stop goes idle and silences the engine") func stop() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.stop()
        #expect(s.state == .idle)
        #expect(e.stopCount >= 1)
    }

    @Test("no voice for the language fails with a name for it") func noVoice() async {
        let engine = FakeSpeechEngine()
        let s = ReadingSession(engine: engine) { _ in nil }
        s.start(plan: ReadingPlan.make(text: "هذا نص. وهذا آخر."), from: 0, onlyThat: false)
        #expect(s.state == .failed(.noVoice(.arabic)))
    }

    @Test("an empty plan is nothing to read") func empty() async {
        let (s, _, _) = make()
        s.start(plan: ReadingPlan.make(text: " "), from: 0, onlyThat: false)
        #expect(s.state == .failed(.nothingToRead))
    }

    @Test("speed applies from the next sentence") func speed() async {
        let (s, e, plan) = make()
        s.start(plan: plan, from: 0, onlyThat: false)
        await settle()
        s.speed = 2
        e.finishCurrent(); await settle()
        #expect(e.speeds == [1, 2])
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingSessionTests`
Expected: FAIL to compile — `ReadingSession` is not defined.

- [ ] **Step 3: Implement**

```swift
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

    public init(engine: SpeechEngine, voiceFor: @escaping (ReadingLanguage) -> SpeechVoice?) {
        self.engine = engine
        self.voiceFor = voiceFor
    }

    public var currentSentence: Int? {
        position < queue.count ? queue[position] : nil
    }

    public func begin() { cancelRun(); state = .loading }

    public func fail(_ failure: ReadingFailure) { cancelRun(); state = .failed(failure) }

    public func start(plan: ReadingPlan, from sentence: Int, onlyThat: Bool) {
        cancelRun()
        guard !plan.sentences.isEmpty else { state = .failed(.nothingToRead); return }
        guard let voice = voiceFor(plan.language) else {
            state = .failed(.noVoice(plan.language)); return
        }
        let first = min(max(sentence, 0), plan.sentences.count - 1)
        self.plan = plan
        self.voice = voice
        queue = onlyThat ? [first] : Array(first..<plan.sentences.count)
        position = 0
        state = .reading
        run()
    }

    public func togglePause() {
        switch state {
        case .reading: engine.pause(); state = .paused
        case .paused: engine.resume(); state = .reading
        default: break
        }
    }

    public func next(unit: ReadingSkip) { move(by: 1, unit: unit) }
    public func previous(unit: ReadingSkip) { move(by: -1, unit: unit) }

    public func jump(toSentence index: Int) {
        guard let plan, index >= 0, index < plan.sentences.count else { return }
        if let at = queue.firstIndex(of: index) {
            position = at
        } else {
            queue = Array(index..<plan.sentences.count)
            position = 0
        }
        restart()
    }

    /// Dictation takes the microphone, and a reader talking over you is useless.
    /// A reader you paused yourself stays paused when dictation ends.
    public func setDictating(_ on: Bool) {
        if on, state == .reading {
            engine.pause(); state = .pausedForDictation
        } else if !on, state == .pausedForDictation {
            engine.resume(); state = .reading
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
        cancelRunKeepingState()
        if state == .paused || state == .pausedForDictation { state = .reading }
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
        task?.cancel()
        task = nil
        engine.stop()
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter ReadingSessionTests`
Expected: PASS, 13 tests. If `speed` fails because the loop read `speed` before the test changed it, confirm `speak` receives `speed` at call time (it does: it is read per sentence).

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/ReadingSession.swift Tests/RawiTests/ReadingSessionTests.swift
git commit -m "feat(reading): the reading session state machine"
```

---

### Task 7: AppleSpeechEngine

**Files:**
- Create: `Sources/RawiCore/Reading/AppleSpeechEngine.swift`
- Test: `Tests/RawiTests/AppleSpeechRateTests.swift`

**Interfaces:**
- Consumes: `SpeechEngine`, `SpeechVoice` (Task 5).
- Produces: `public final class AppleSpeechEngine: SpeechEngine` with `public init()`; `public static func rate(forSpeed speed: Double) -> Float` (pure).

- [ ] **Step 1: Write the failing test**

```swift
import Testing
import AVFoundation
@testable import RawiCore

@Suite("Apple speech rate") struct AppleSpeechRateTests {
    @Test("1x is the system default rate") func normal() {
        #expect(AppleSpeechEngine.rate(forSpeed: 1) == AVSpeechUtteranceDefaultSpeechRate)
    }
    @Test("faster is a higher rate and slower a lower one") func ordering() {
        #expect(AppleSpeechEngine.rate(forSpeed: 1.5) > AppleSpeechEngine.rate(forSpeed: 1))
        #expect(AppleSpeechEngine.rate(forSpeed: 0.75) < AppleSpeechEngine.rate(forSpeed: 1))
    }
    @Test("it never leaves the range AVFoundation accepts") func clamped() {
        #expect(AppleSpeechEngine.rate(forSpeed: 3) <= AVSpeechUtteranceMaximumSpeechRate)
        #expect(AppleSpeechEngine.rate(forSpeed: 0.01) >= AVSpeechUtteranceMinimumSpeechRate)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter AppleSpeechRateTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

```swift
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
```

- [ ] **Step 4: Run to verify it passes, and hear it**

Run: `swift test --filter AppleSpeechRateTests`
Expected: PASS, 3 tests.

Then a manual check (the engine itself needs a speaker): after Task 11, `Task 13` covers hearing it. For now confirm it builds: `swift build`. Expected: success.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/AppleSpeechEngine.swift Tests/RawiTests/AppleSpeechRateTests.swift
git commit -m "feat(reading): Apple speech engine"
```

---

### Task 8: TextSource — read the page and the highlight

**Files:**
- Create: `Sources/RawiCore/Reading/TextSource.swift`
- Test: `Tests/RawiTests/PageStartTests.swift`

**Interfaces:**
- Consumes: `HighlightLocator`, `ReadingPlan` (Tasks 2, 3).
- Produces:
  - `public struct PageText: Equatable, Sendable { public let text: String; public let highlight: String?; public let highlightHint: Int? }`
  - `@MainActor public protocol TextSourcing { func readPage() async throws -> PageText }`; `public enum TextSourceError: Error, Equatable { case noAccessibility, nothing }`
  - `public struct PageStart: Equatable, Sendable { public let sentence: Int; public let onlyHighlight: Bool; public let note: String? }` and `public enum PageStarter { public static func start(page: PageText, plan: ReadingPlan, mode: ReadingHighlightMode) -> PageStart }` (pure).
  - `public final class SystemTextSource: TextSourcing`.

- [ ] **Step 1: Write the failing tests for the pure part**

```swift
import Testing
@testable import RawiCore

@Suite("Where a read starts") struct PageStartTests {
    func start(_ highlight: String?, mode: ReadingHighlightMode = .toEnd, hint: Int? = nil,
               text: String = "Alpha one. Beta two. Gamma three.") -> PageStart {
        let page = PageText(text: text, highlight: highlight, highlightHint: hint)
        return PageStarter.start(page: page, plan: ReadingPlan.make(text: text), mode: mode)
    }

    @Test("no highlight reads from the top") func top() {
        #expect(start(nil) == PageStart(sentence: 0, onlyHighlight: false, note: nil))
    }

    @Test("a highlight starts there and reads on") func fromHighlight() {
        #expect(start("Beta two.") == PageStart(sentence: 1, onlyHighlight: false, note: nil))
    }

    @Test("a mid-sentence highlight starts at the sentence it is in") func midSentence() {
        #expect(start("two.").sentence == 1)
    }

    @Test("'only itself' reads just the highlight") func only() {
        #expect(start("Beta two.", mode: .only).onlyHighlight)
    }

    @Test("a highlight Rawi cannot find on the page is read on its own, and says so") func missing() {
        let s = PageStarter.start(page: PageText(text: "Alpha one.", highlight: "Elsewhere text.", highlightHint: nil),
                                  plan: ReadingPlan.make(text: "Alpha one."), mode: .toEnd)
        #expect(s.onlyHighlight)
        #expect(s.note == "Reading only your highlight. Rawi couldn’t find it on the page.")
    }

    @Test("a repeated sentence says which one Rawi took") func ambiguous() {
        let s = start("Same.", text: "Same. Other. Same.")
        #expect(s.sentence == 0)
        #expect(s.note == "That sentence appears more than once. Rawi started at the first.")
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter PageStartTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

```swift
import AppKit
import ApplicationServices

public struct PageText: Equatable, Sendable {
    public let text: String
    public let highlight: String?
    /// Where the app says the selection starts, in `Character` offsets, if it said.
    public let highlightHint: Int?

    public init(text: String, highlight: String?, highlightHint: Int?) {
        self.text = text; self.highlight = highlight; self.highlightHint = highlightHint
    }
}

public enum TextSourceError: Error, Equatable { case noAccessibility, nothing }

@MainActor
public protocol TextSourcing {
    func readPage() async throws -> PageText
}

public struct PageStart: Equatable, Sendable {
    public let sentence: Int
    public let onlyHighlight: Bool
    public let note: String?
}

public enum PageStarter {
    public static func start(page: PageText, plan: ReadingPlan, mode: ReadingHighlightMode) -> PageStart {
        guard let highlight = page.highlight?.trimmingCharacters(in: .whitespacesAndNewlines),
              !highlight.isEmpty else {
            return PageStart(sentence: 0, onlyHighlight: false, note: nil)
        }
        guard let match = HighlightLocator.locate(highlight, in: page.text, hint: page.highlightHint),
              let sentence = plan.sentenceIndex(atOrAfter: match.offset) else {
            return PageStart(sentence: 0, onlyHighlight: true,
                             note: "Reading only your highlight. Rawi couldn’t find it on the page.")
        }
        return PageStart(sentence: sentence, onlyHighlight: mode == .only,
                         note: match.ambiguous
                            ? "That sentence appears more than once. Rawi started at the first."
                            : nil)
    }
}

/// Reads the front window's text.
///
/// Accessibility first: it asks the focused element for its text and its selected
/// range, touching nothing the user can see. Chromium and Electron build their
/// accessibility tree only when asked, so `AXManualAccessibility` is set first,
/// exactly as `SystemFocusProbe` does (and `AXEnhancedUserInterface` is not, for
/// the same window-manager reason).
///
/// When an app gives no text that way, it falls back to select-all and copy, with
/// the clipboard stashed and restored around it.
@MainActor
public final class SystemTextSource: TextSourcing {
    public init() {}

    public func readPage() async throws -> PageText {
        guard AXIsProcessTrusted() else { throw TextSourceError.noAccessibility }
        guard let front = NSWorkspace.shared.frontmostApplication else { throw TextSourceError.nothing }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        if let page = readViaAccessibility(app) { return page }
        if let page = await readViaClipboard() { return page }
        throw TextSourceError.nothing
    }

    private func readViaAccessibility(_ app: AXUIElement) -> PageText? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let element = ref as! AXUIElement

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
              let text = value as? String, text.count > 1 else { return nil }

        var selected: CFTypeRef?
        let highlight = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected)
            == .success ? (selected as? String) : nil

        var hint: Int?
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeRef, CFGetTypeID(rangeRef) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(rangeRef as! AXValue, .cfRange, &range), range.length > 0 {
                // AX counts UTF-16 units; the plan counts Characters.
                let utf16 = Array(text.utf16)
                if range.location <= utf16.count {
                    let prefix = String(decoding: utf16[0..<range.location], as: UTF16.self)
                    hint = prefix.count
                }
            }
        }
        return PageText(text: text, highlight: (highlight?.isEmpty ?? true) ? nil : highlight,
                        highlightHint: hint)
    }

    /// Select all, copy, put the clipboard back. Rawi already pastes with a
    /// synthesized ⌘V; this is the same trick the other way round.
    private func readViaClipboard() async -> PageText? {
        let pb = NSPasteboard.general
        let stash = PasteboardStash.capture(pb)
        defer { stash.restore(to: pb) }

        // The highlight first: copy what is selected, if anything.
        let before = pb.changeCount
        press(key: 8)                                   // ⌘C
        try? await Task.sleep(for: .milliseconds(120))
        let highlight = pb.changeCount != before ? pb.string(forType: .string) : nil

        let beforeAll = pb.changeCount
        press(key: 0)                                   // ⌘A
        press(key: 8)                                   // ⌘C
        try? await Task.sleep(for: .milliseconds(180))
        guard pb.changeCount != beforeAll, let page = pb.string(forType: .string),
              !page.isEmpty else { return nil }
        // Select-all replaced the user's highlight; there is no cheap, safe way to
        // restore it, so the highlight is carried as text and located in the page.
        return PageText(text: page, highlight: highlight, highlightHint: nil)
    }

    private func press(key code: CGKeyCode) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter PageStartTests && swift build`
Expected: PASS, 6 tests, and a clean build. (The AX and clipboard paths are checked by hand in Task 13; they need a real app.)

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/TextSource.swift Tests/RawiTests/PageStartTests.swift
git commit -m "feat(reading): read the page and the highlight, and decide where to start"
```

---

### Task 9: ReadingController — one object the app talks to

**Files:**
- Create: `Sources/RawiCore/Reading/ReadingController.swift`
- Test: `Tests/RawiTests/ReadingControllerTests.swift`

**Interfaces:**
- Consumes: `ReadingSession`, `TextSourcing`, `PageStarter`, `ReadingSettings`, `VoiceChooser`.
- Produces: `@MainActor public final class ReadingController: ObservableObject` with `public let session: ReadingSession`; `@Published public private(set) var note: String?`; `init(engine: SpeechEngine, source: TextSourcing, settings: @escaping () -> ReadingSettings)`; `func readPage() async` (hotkey / icon); `func toggleOrRead() async` (hotkey: pause/resume when active, else read); `func readSelection(_ text: String) async` (Services: highlight text only, optionally continuing when the page is available); `func stop()`; `func setDictating(_ on: Bool)`.

- [ ] **Step 1: Write the failing tests**

```swift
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

    @Test("a Services highlight continues to the end when the page can be read") func servicesContinues() async {
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: nil, highlightHint: nil)))
        await c.readSelection("Two."); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two.", "Three."])
    }

    @Test("settings choose only-that for a highlight") func onlyMode() async {
        var s = ReadingSettings(); s.highlight = .only
        let (c, e) = make(.success(PageText(text: "One. Two. Three.", highlight: "Two.", highlightHint: nil)), settings: s)
        await c.readPage(); await settle()
        e.finishCurrent(); await settle()
        #expect(e.spoken == ["Two."])
        #expect(c.session.state == .finished)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingControllerTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

```swift
import Foundation

@MainActor
public final class ReadingController: ObservableObject {
    public let session: ReadingSession
    /// A line for the banner, set when Rawi did something the user should know.
    @Published public private(set) var note: String?

    private let source: TextSourcing
    private let settings: () -> ReadingSettings
    private let engine: SpeechEngine

    public init(engine: SpeechEngine, source: TextSourcing,
                settings: @escaping () -> ReadingSettings) {
        self.engine = engine
        self.source = source
        self.settings = settings
        self.session = ReadingSession(engine: engine) { language in
            let s = settings()
            let preferred = language == .arabic ? s.arabicVoice : s.englishVoice
            return VoiceChooser.choose(language: language, preferred: preferred, from: engine.voices)
        }
        session.speed = settings().speed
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
        session.speed = settings().speed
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
    /// it works without Accessibility. With Accessibility Rawi also reads the page
    /// and continues from the highlight to the end.
    public func readSelection(_ text: String) async {
        note = nil
        session.speed = settings().speed
        session.begin()
        if let page = try? await source.readPage() {
            let withHighlight = PageText(text: page.text, highlight: text, highlightHint: nil)
            let plan = ReadingPlan.make(text: page.text)
            let start = PageStarter.start(page: withHighlight, plan: plan, mode: settings().highlight)
            // Only trust the page if the highlight is actually on it.
            if HighlightLocator.locate(text, in: page.text, hint: nil) != nil {
                note = start.note
                session.start(plan: plan, from: start.sentence, onlyThat: start.onlyHighlight)
                return
            }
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
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter ReadingControllerTests`
Expected: PASS, 8 tests. Note the "without Accessibility" message is shown whenever the page can't be read, which includes a page that simply has no text; Task 13 checks the wording against both cases.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/ReadingController.swift Tests/RawiTests/ReadingControllerTests.swift
git commit -m "feat(reading): controller joining text source, plan and session"
```

---

### Task 10: The Reading screen in the main window

**Files:**
- Modify: `Sources/RawiCore/UI/SettingsView.swift` (`Key`, `value(for:)`, `set`, keys section)
- Modify: `Sources/RawiCore/UI/MainWindow.swift` (`Screen`, `MainWindowView`, `MainWindow`)
- Create: `Sources/RawiCore/UI/ReadingView.swift`
- Test: `Tests/RawiTests/ReadingScreenTests.swift`

**Interfaces:**
- Consumes: `SettingsViewModel` (config + `HotkeyField`), `ReadingSettings`, `SpeechVoice`, `RowGroup`, `Row`, `ScreenHeader`, `RawiColors`.
- Produces: `Screen.reading` placed directly after `.destinations` and before `.settings`; `SettingsViewModel.Key.read`; `ReadingViewModel`; `ReadingView`.

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
import Foundation
@testable import RawiCore

@MainActor
@Suite("Reading screen") struct ReadingScreenTests {
    @Test("Reading sits under Customize, right after Destinations") func rail() {
        let customize = Screen.groups.first { $0.title == "Customize" }!
        #expect(customize.items.last == .reading)
        #expect(customize.items.dropLast().last == .destinations)
        #expect(Screen.groups.last!.items == [.settings])
    }

    @Test("Settings moves to ⌘10 and Reading takes ⌘9") func numbers() {
        #expect((Screen.allCases.firstIndex(of: .reading) ?? 0) + 1 == 9)
        #expect((Screen.allCases.firstIndex(of: .settings) ?? 0) + 1 == 10)
    }

    @Test("the read key lives on the Reading screen, not in Settings' key list") func keyList() {
        #expect(SettingsViewModel.Key.settingsKeys.contains(.read) == false)
        #expect(SettingsViewModel.Key.allCases.contains(.read))
    }

    @Test("assigning the read key writes readHotkey and refuses a clash") func assignRead() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rawi-read-\(UUID()).json")
        let model = SettingsViewModel(config: .default, url: url, inputMonitoringGranted: false)
        #expect(model.assign("ctrl+option+y", to: .read) == .saved)
        #expect(model.config.readHotkey == "ctrl+option+y")
        // transform is ctrl+option+t by default
        #expect(model.assign("ctrl+option+t", to: .read) == .clashes(with: .transform))
        #expect(model.config.readHotkey == "ctrl+option+y")
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingScreenTests`
Expected: FAIL to compile — `Screen.reading` and `Key.read` are missing.

- [ ] **Step 3: Implement**

`SettingsView.swift`, in `enum Key`:

```swift
        case dictate, transform, command, cancel, read

        /// The keys the Settings screen lists. Read aloud has its own screen.
        public static var settingsKeys: [Key] { allCases.filter { $0 != .read } }
```
In `label` add `case .read: "Read aloud"`; in `detail` add `case .read: "Reads the page, or from your highlight. Press again to pause."`; in `value(for:)` add `case .read: config.readHotkey`; in `set(_:for:)` add `case .read: config.readHotkey = raw`. In `keysSection` change `ForEach(SettingsViewModel.Key.allCases, ...)` to `ForEach(SettingsViewModel.Key.settingsKeys, ...)`.

`MainWindow.swift`, in `enum Screen`: add `case reading = "Reading"` between `destinations` and `settings`; in `symbol` add `case .reading: "waveform"`; in `groups`: `("Customize", [.dictionary, .snippets, .transforms, .commands, .destinations, .reading])`. In `MainWindowView` add `@ObservedObject var reading: ReadingViewModel` and in the `switch` add `case .reading: ReadingView(model: reading, settings: settings)`. In `MainWindow`, add `public let reading = ReadingViewModel()`, pass it where `MainWindowView(...)` is built, and where `settings` is created make `reading.settings = settings` (the screen reuses the settings view model so the shortcut field, saving and clash offers are the same code).

`Sources/RawiCore/UI/ReadingView.swift`:

```swift
import SwiftUI

@MainActor
public final class ReadingViewModel: ObservableObject {
    /// Voices the engines can offer right now. Set by the app once engines exist.
    @Published public var voices: [SpeechVoice] = []
    /// Whether the natural voice is installed, and download progress 0...1 if not done.
    @Published public var naturalInstalled = false
    @Published public var naturalProgress: Double?
    @Published public var accessibilityGranted = Permissions.current().accessibility
    public var playSample: ((SpeechVoice) -> Void)?
    public var downloadNatural: (() -> Void)?
    public var openAccessibility: (() -> Void)?
    public var settings: SettingsViewModel?
    public init() {}
}

struct ReadingView: View {
    @ObservedObject var model: ReadingViewModel
    @ObservedObject var settings: SettingsViewModel
    private func c(_ t: ColorToken) -> Color { RawiColors.color(t, settings.appearance) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: "Reading", appearance: settings.appearance,
                             subtitle: "Rawi reads pages and highlights aloud, in any app. "
                                     + "Arabic stays Arabic: no translation, ever.")
                shortcutSection
                voiceSection(.english, title: "English")
                voiceSection(.arabic, title: "Arabic")
                behaviourSection
                accessibilitySection
            }
            .padding(.horizontal, 24).padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(c(.surface))
    }

    // MARK: sections

    private var shortcutSection: some View {
        card("Shortcut", "Click the shortcut and press the combination you want. It must include a "
                       + "modifier. Press it again while reading to pause.") {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SettingsViewModel.Key.read.label).font(.system(size: TypeScale.body))
                        .foregroundStyle(c(.bone))
                    Text(SettingsViewModel.Key.read.detail).font(.system(size: TypeScale.small))
                        .foregroundStyle(c(.faint))
                }.frame(minWidth: 230, maxWidth: 260, alignment: .leading)
                HotkeyField(raw: settings.value(for: .read),
                            recording: settings.recording == SettingsViewModel.Key.read.rawValue,
                            clashes: settings.clashes(.read), appearance: settings.appearance,
                            onStart: { settings.beginCapture(.read) },
                            onCapture: { raw in settings.endCapture(); if let raw { settings.assign(raw, to: .read) } })
                Spacer()
            }
            if let clash = settings.pendingClash {
                HStack(spacing: 10) {
                    Text("\(HotkeyConfig.symbolic(clash.pressed)) is \(clash.owner.label).")
                        .font(.system(size: TypeScale.body)).foregroundStyle(c(.bone))
                    Button { settings.swapPending() } label: {
                        Text("Swap them").font(.system(size: TypeScale.small, weight: .medium))
                            .foregroundStyle(c(.ink)).padding(.horizontal, 11).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: Radius.control).fill(c(.saffron)))
                    }.buttonStyle(.plain)
                    Button { settings.dismissPending() } label: {
                        Text("Keep as it was").font(.system(size: TypeScale.small)).foregroundStyle(c(.muted))
                    }.buttonStyle(.plain)
                    Spacer()
                }
            }
        }
    }

    private func voiceSection(_ language: ReadingLanguage, title: String) -> some View {
        let all = model.voices.filter { $0.language == language }
        let selected = language == .english ? settings.config.reading.englishVoice
                                            : settings.config.reading.arabicVoice
        return card("\(title) voice", language == .english
                    ? "Rawi picks the voice from the page's language. Voices run on this Mac."
                    : "Apple's Arabic voices. Add more in System Settings, Accessibility, Spoken Content.") {
            if language == .english, !model.naturalInstalled {
                HStack {
                    Text("Natural voices").font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
                    Spacer()
                    if let p = model.naturalProgress {
                        ProgressView(value: p).frame(width: 120).tint(c(.saffron))
                    } else {
                        Button { model.downloadNatural?() } label: {
                            Text("Get natural voices · about 300 MB")
                                .font(.system(size: TypeScale.small, weight: .medium))
                                .foregroundStyle(c(.ink)).padding(.horizontal, 12).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: Radius.control).fill(c(.bone)))
                        }.buttonStyle(.plain)
                    }
                }
            }
            RowGroup(appearance: settings.appearance, scrolls: false) {
                ForEach(all, id: \.id) { voice in
                    Row(appearance: settings.appearance, selected: voice.name == selected) {
                        HStack {
                            Button {
                                if language == .english { settings.config.reading.englishVoice = voice.name }
                                else { settings.config.reading.arabicVoice = voice.name }
                                settings.save()
                            } label: {
                                Text(voice.name).font(.system(size: TypeScale.body, weight: .medium))
                                    .foregroundStyle(c(.bone))
                                + Text(voice.isNatural ? "  Natural" : "  Apple")
                                    .font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
                            }.buttonStyle(.plain)
                            Spacer()
                            Button { model.playSample?(voice) } label: {
                                Text("Play sample").font(.system(size: TypeScale.small))
                                    .foregroundStyle(c(.bone)).padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: Radius.control).fill(c(.surface))
                                        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(c(.edge))))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var behaviourSection: some View {
        card("How it behaves", "The Rawi icon floats at the screen edge. Click it to read the page, "
                             + "or use the shortcut above.") {
            optionRow("Default speed", "Change it any time from the icon's controls.",
                      options: [0.75, 1, 1.25, 1.5, 2, 3].map { v in
                          (label: v == 1 ? "1×" : "\(v)×".replacingOccurrences(of: ".0×", with: "×"),
                           on: settings.config.reading.speed == v,
                           pick: { settings.config.reading.speed = v; settings.save() }) })
            optionRow("Skip buttons jump", "Back and next move by this much.",
                      options: [("A sentence", settings.config.reading.skip == .sentence,
                                 { settings.config.reading.skip = .sentence; settings.save() }),
                                ("A paragraph", settings.config.reading.skip == .paragraph,
                                 { settings.config.reading.skip = .paragraph; settings.save() })])
            optionRow("A highlight reads", "From the highlight to the end of the page, or only the highlight.",
                      options: [("To the end", settings.config.reading.highlight == .toEnd,
                                 { settings.config.reading.highlight = .toEnd; settings.save() }),
                                ("Only itself", settings.config.reading.highlight == .only,
                                 { settings.config.reading.highlight = .only; settings.save() })])
            optionRow("Icon sits on the", "Which screen edge the Rawi icon floats on.",
                      options: [("Left", settings.config.reading.iconEdge == .left,
                                 { settings.config.reading.iconEdge = .left; settings.save() }),
                                ("Right", settings.config.reading.iconEdge == .right,
                                 { settings.config.reading.iconEdge = .right; settings.save() })])
            toggle("Show the Rawi icon on the screen edge", "Off means the shortcut and right-click only.",
                   \.showIcon)
            toggle("Open the follow-along panel automatically",
                   "Off by default. Always one click away from the icon's controls.", \.autoPanel)
            toggle("Highlight in the app too",
                   "Only in apps that let Rawi see their text. The panel never depends on it.", \.inAppHighlight)
            toggle("Pause while I dictate",
                   "Holding the dictate key pauses the reader and resumes it after.", \.pauseWhileDictating)
            toggle("Show Read with Rawi in right-click Services",
                   "Appears under right-click, Services, for any selected text.", \.servicesItem)
        }
    }

    private var accessibilitySection: some View {
        card("Accessibility", model.accessibilityGranted
             ? "Allowed. Rawi can read a whole page and continue from your highlight."
             : "Not allowed. Highlighted text still reads from right-click, Services. Rawi can’t see "
               + "the rest of the page.") {
            if !model.accessibilityGranted {
                Button { model.openAccessibility?() } label: {
                    Text("Allow…").font(.system(size: TypeScale.small, weight: .medium))
                        .foregroundStyle(c(.clay)).padding(.horizontal, 12).padding(.vertical, 6)
                        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(c(.clay)))
                }.buttonStyle(.plain)
            }
        }
    }

    // MARK: pieces (same shapes as SettingsView)

    private func card<Content: View>(_ title: String, _ detail: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: TypeScale.body, weight: .semibold)).foregroundStyle(c(.bone))
                Text(detail).font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(c(.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(c(.edge))))
    }

    private func optionRow(_ title: String, _ help: String,
                           options: [(label: String, on: Bool, pick: () -> Void)]) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: TypeScale.body)).foregroundStyle(c(.bone))
                Text(help).font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
            }
            Spacer()
            HStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                    Button(action: o.pick) {
                        Text(o.label).font(.system(size: TypeScale.body, weight: o.on ? .medium : .regular))
                            .foregroundStyle(o.on ? c(.ink) : c(.muted))
                            .padding(.horizontal, 13).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: Radius.control).fill(o.on ? c(.bone) : c(.raised)))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func toggle(_ title: String, _ help: String,
                        _ key: WritableKeyPath<ReadingSettings, Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: TypeScale.body)).foregroundStyle(c(.bone))
                Text(help).font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
            }
            Spacer()
            Toggle("", isOn: Binding(get: { settings.config.reading[keyPath: key] },
                                     set: { settings.config.reading[keyPath: key] = $0; settings.save() }))
                .labelsHidden().tint(c(.saffron))
        }
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `swift test --filter ReadingScreenTests && swift test --filter KeyboardNavigationTests && swift build`
Expected: PASS and a clean build. `KeyboardNavigationTests` is run because it covers the `⌘n` screen shortcuts, which shift by one; if it asserts a specific number for Settings, update that assertion to 10 in the same commit.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/UI/ReadingView.swift Sources/RawiCore/UI/SettingsView.swift Sources/RawiCore/UI/MainWindow.swift Tests/RawiTests/ReadingScreenTests.swift Tests/RawiTests
git commit -m "feat(reading): the Reading screen in the rail"
```

---

### Task 11: The floating icon, banner, controls and panel

**Files:**
- Create: `Sources/RawiCore/UI/ReadingIconView.swift`, `Sources/RawiCore/UI/ReadingPanelView.swift`, `Sources/RawiCore/UI/ReadingIconWindow.swift`
- Test: `Tests/RawiTests/ReadingIconStateTests.swift`

**Interfaces:**
- Consumes: `ReadingController`, `ReadingSession`, `ReadingState`, `RawiMarkShape`, `MarkMotion`, `RawiColors.pill`.
- Produces:
  - `public enum ReadingIconTone { case idle, working, paused, dictating, finished, needsYou }` and `public enum ReadingIconStyle { public static func tone(for state: ReadingState) -> ReadingIconTone; public static func isWorking(_ state: ReadingState) -> Bool; public static func color(_ tone: ReadingIconTone) -> ColorToken }`
  - `public struct ReadingBannerText: Equatable { title: String; detail: String? }` and `ReadingIconStyle.banner(for: ReadingState, note: String?) -> ReadingBannerText?`
  - `@MainActor public final class ReadingIconWindow` with `init(controller: ReadingController, settings: @escaping () -> ReadingSettings)`, `show()`, `hide()`, `refresh()`.

- [ ] **Step 1: Write the failing tests (the state-to-look mapping is pure)**

```swift
import Testing
@testable import RawiCore

@Suite("Reading icon state") struct ReadingIconStateTests {
    @Test("saffron while working, muted while dictation has the mic") func tones() {
        #expect(ReadingIconStyle.tone(for: .reading) == .working)
        #expect(ReadingIconStyle.tone(for: .loading) == .working)
        #expect(ReadingIconStyle.tone(for: .paused) == .paused)
        #expect(ReadingIconStyle.tone(for: .pausedForDictation) == .dictating)
        #expect(ReadingIconStyle.tone(for: .finished) == .finished)
        #expect(ReadingIconStyle.tone(for: .failed(.noAccessibility)) == .needsYou)
        #expect(ReadingIconStyle.tone(for: .idle) == .idle)
    }

    @Test("the mark only moves while it is working") func working() {
        #expect(ReadingIconStyle.isWorking(.loading))
        #expect(ReadingIconStyle.isWorking(.reading))
        #expect(!ReadingIconStyle.isWorking(.paused))
        #expect(!ReadingIconStyle.isWorking(.pausedForDictation))
        #expect(!ReadingIconStyle.isWorking(.finished))
    }

    @Test("colours come from the brand tokens") func colours() {
        #expect(ReadingIconStyle.color(.working) == .saffron)
        #expect(ReadingIconStyle.color(.finished) == .verdigris)
        #expect(ReadingIconStyle.color(.needsYou) == .clay)
        #expect(ReadingIconStyle.color(.dictating) == .muted)
        #expect(ReadingIconStyle.color(.idle) == .muted)
    }

    @Test("banners say what is needed, and idle and reading have none") func banners() {
        #expect(ReadingIconStyle.banner(for: .idle, note: nil) == nil)
        #expect(ReadingIconStyle.banner(for: .reading, note: nil) == nil)
        #expect(ReadingIconStyle.banner(for: .loading, note: nil)?.title == "Getting the page…")
        #expect(ReadingIconStyle.banner(for: .failed(.noAccessibility), note: nil)?.title
                == "Rawi can’t read this page yet")
        #expect(ReadingIconStyle.banner(for: .failed(.nothingToRead), note: nil)?.title
                == "Nothing to read here")
        #expect(ReadingIconStyle.banner(for: .failed(.noVoice(.arabic)), note: nil)?.title
                == "No Arabic voice installed")
        #expect(ReadingIconStyle.banner(for: .reading, note: "Highlight only")?.title == "Highlight only")
        #expect(ReadingIconStyle.banner(for: .pausedForDictation, note: nil)?.title == "Paused for dictation")
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter ReadingIconStateTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement the mapping and views**

`ReadingIconView.swift`:

```swift
import SwiftUI

public enum ReadingIconTone: Equatable { case idle, working, paused, dictating, finished, needsYou }

public struct ReadingBannerText: Equatable {
    public let title: String
    public let detail: String?
}

public enum ReadingIconStyle {
    public static func tone(for state: ReadingState) -> ReadingIconTone {
        switch state {
        case .idle: .idle
        case .loading, .reading: .working
        case .paused: .paused
        case .pausedForDictation: .dictating
        case .finished: .finished
        case .failed: .needsYou
        }
    }

    public static func isWorking(_ state: ReadingState) -> Bool {
        state == .loading || state == .reading
    }

    /// Reading is saffron, the brand colour. Dictation also owns saffron, so while
    /// it has the microphone the reader steps back to grey instead of competing.
    public static func color(_ tone: ReadingIconTone) -> ColorToken {
        switch tone {
        case .working, .paused: .saffron
        case .finished: .verdigris
        case .needsYou: .clay
        case .idle, .dictating: .muted
        }
    }

    public static func banner(for state: ReadingState, note: String?) -> ReadingBannerText? {
        switch state {
        case .loading: return ReadingBannerText(title: "Getting the page…", detail: nil)
        case .finished: return ReadingBannerText(title: "Finished", detail: nil)
        case .pausedForDictation: return ReadingBannerText(title: "Paused for dictation", detail: nil)
        case .failed(.noAccessibility):
            return ReadingBannerText(title: "Rawi can’t read this page yet",
                detail: "Allow Accessibility, or highlight text and use right-click, Services, Read with Rawi.")
        case .failed(.nothingToRead):
            return ReadingBannerText(title: "Nothing to read here", detail: "Rawi found no text in this window.")
        case .failed(.noVoice(let language)):
            let name = language == .arabic ? "Arabic" : "English"
            return ReadingBannerText(title: "No \(name) voice installed",
                detail: "Add one in System Settings, Accessibility, Spoken Content.")
        case .failed(.engine(let message)):
            return ReadingBannerText(title: "Rawi couldn’t read this", detail: message)
        case .reading, .paused:
            return note.map { ReadingBannerText(title: "Highlight only", detail: $0 == "Highlight only" ? nil : $0) }
                .map { $0.detail == nil ? ReadingBannerText(title: note!, detail: nil) : $0 }
        case .idle: return nil
        }
    }
}

/// The Rawi mark, 54pt in a dark rounded square. Always dark: it floats over
/// other people's windows.
struct ReadingIconView: View {
    @ObservedObject var controller: ReadingController
    @ObservedObject var session: ReadingSession
    var settings: ReadingSettings
    var onPanel: () -> Void
    @State private var open = false
    @State private var motion = MarkMotion.rest
    @State private var started = Date()

    private func p(_ t: ColorToken) -> Color { RawiColors.pill(t) }

    var body: some View {
        VStack(spacing: 10) {
            Button(action: tap) {
                ZStack(alignment: .bottom) {
                    RawiMarkShape(motion: motion)
                        .stroke(p(ReadingIconStyle.color(ReadingIconStyle.tone(for: session.state))),
                                style: RawiMarkShape.stroke(for: 30))
                        .frame(width: 30, height: 30)
                        .frame(width: 54, height: 54)
                    if session.state == .reading || session.state == .paused {
                        ProgressView(value: progress).progressViewStyle(.linear)
                            .tint(p(.saffron)).frame(width: 34).padding(.bottom, 5)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 17).fill(p(.ink))
                    .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(p(.edge))))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(active ? "Rawi reading controls" : "Read this page with Rawi")

            if open && active { strip }
        }
        .frame(width: 70)
        .onReceive(Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()) { _ in
            let working = ReadingIconStyle.isWorking(session.state)
            guard working || !motion.isSettled else { return }
            motion.advance(to: working ? .transcribing : .idle, dt: 1.0 / 30,
                           elapsed: Date().timeIntervalSince(started))
        }
        .onChange(of: session.state) { _, state in
            if !ReadingIconStyle.isWorking(state) { started = Date() }
            if state == .idle || state == .finished { open = false }
        }
    }

    private var active: Bool {
        session.state == .reading || session.state == .paused || session.state == .pausedForDictation
    }

    private var progress: Double {
        guard !session.queue.isEmpty else { return 0 }
        return Double(session.position) / Double(session.queue.count)
    }

    private func tap() {
        if active { open.toggle() }
        else if session.state == .loading { return }
        else if case .failed = session.state { controller.stop() }
        else { Task { await controller.readPage() } }
    }

    private var strip: some View {
        VStack(spacing: 4) {
            button(session.state == .paused ? "play.fill" : "pause.fill", fill: true) { session.togglePause() }
            button("backward.end.fill") { session.previous(unit: settings.skip) }
            button("forward.end.fill") { session.next(unit: settings.skip) }
            Text("\(min(session.position + 1, session.queue.count))/\(session.queue.count)")
                .font(.system(size: TypeScale.micro).monospaced()).foregroundStyle(p(.muted))
            Button { cycleSpeed() } label: {
                Text(speedLabel).font(.system(size: TypeScale.small, weight: .semibold).monospaced())
                    .foregroundStyle(p(.bone)).frame(width: 40, height: 32)
                    .background(RoundedRectangle(cornerRadius: Radius.control).fill(p(.surface))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(p(.edge))))
            }.buttonStyle(.plain)
            button("list.bullet", action: onPanel)
            button("xmark") { controller.stop() }
        }
        .padding(7).frame(width: 54)
        .background(RoundedRectangle(cornerRadius: 17).fill(p(.ink))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(p(.edge))))
    }

    private func button(_ symbol: String, fill: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16))
                .foregroundStyle(fill ? p(.ink) : p(.muted))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(fill ? p(.saffron) : .clear))
        }.buttonStyle(.plain)
    }

    private var speedLabel: String { session.speed == 1 ? "1×" : "\(session.speed)×".replacingOccurrences(of: ".0×", with: "×") }
    private func cycleSpeed() {
        let steps = [0.75, 1, 1.25, 1.5, 2, 3]
        let at = steps.firstIndex(of: session.speed) ?? 1
        session.speed = steps[(at + 1) % steps.count]
    }
}

/// The message that appears at the top right, like a macOS notification. It sits
/// away from the text being read.
struct ReadingBannerView: View {
    let text: ReadingBannerText
    private func p(_ t: ColorToken) -> Color { RawiColors.pill(t) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text.title).font(.system(size: TypeScale.body, weight: .semibold)).foregroundStyle(p(.bone))
            if let detail = text.detail {
                Text(detail).font(.system(size: TypeScale.small)).foregroundStyle(p(.muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(width: 300, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.edge))))
    }
}
```

`ReadingPanelView.swift` (the navigator):

```swift
import SwiftUI

/// Not a copy of the page. It shows the sentence being read, the time left, and
/// the page's paragraphs to jump between.
struct ReadingPanelView: View {
    @ObservedObject var session: ReadingSession
    private func p(_ t: ColorToken) -> Color { RawiColors.pill(t) }

    private var plan: ReadingPlan? { session.plan }

    private var left: String {
        guard let plan else { return "" }
        let chars = session.queue.dropFirst(session.position).reduce(0) { $0 + plan.sentences[$1].text.count }
        let seconds = Double(chars) / 15 / max(session.speed, 0.5)
        return seconds < 45 ? "Under a minute left" : "About \(Int((seconds / 60).rounded())) min left"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Reading").font(.system(size: TypeScale.heading, weight: .semibold)).foregroundStyle(p(.bone))
                Text(left).font(.system(size: TypeScale.small)).foregroundStyle(p(.faint))
            }
            if let plan, let index = session.currentSentence {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NOW READING").font(.system(size: TypeScale.micro, weight: .medium).monospaced())
                        .tracking(1.1).foregroundStyle(p(.saffron))
                    Text(plan.sentences[index].text).font(.system(size: TypeScale.heading))
                        .foregroundStyle(p(.bone)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.saffron).opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.saffron).opacity(0.45))))
                Text("JUMP TO").font(.system(size: TypeScale.micro, weight: .medium).monospaced())
                    .tracking(1.1).foregroundStyle(p(.faint))
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(0..<plan.paragraphCount, id: \.self) { para in
                            paragraphRow(plan: plan, paragraph: para, current: plan.sentences[index].paragraph)
                        }
                    }
                }
            }
        }
        .padding(16).frame(width: 340)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.edge))))
        .environment(\.layoutDirection, plan?.language == .arabic ? .rightToLeft : .leftToRight)
    }

    private func paragraphRow(plan: ReadingPlan, paragraph: Int, current: Int) -> some View {
        let first = plan.firstSentence(ofParagraph: paragraph) ?? 0
        let words = plan.sentences[first].text.split(separator: " ")
        let label = words.prefix(7).joined(separator: " ") + (words.count > 7 ? "…" : "")
        let mark = paragraph == current ? "▶" : (paragraph < current ? "✓" : "\(paragraph + 1)")
        return Button { session.jump(toSentence: first) } label: {
            HStack(spacing: 10) {
                Text(mark).font(.system(size: TypeScale.small).monospaced())
                    .foregroundStyle(paragraph == current ? p(.saffron) : (paragraph < current ? p(.verdigris) : p(.faint)))
                    .frame(width: 18)
                Text(label).font(.system(size: TypeScale.body))
                    .foregroundStyle(paragraph < current ? p(.faint) : p(.bone))
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: Radius.control)
                .fill(paragraph == current ? p(.saffron).opacity(0.14) : .clear))
        }.buttonStyle(.plain)
    }
}
```

`ReadingIconWindow.swift`: two non-activating panels (never take focus, like `PillWindow`'s `NonActivatingPanel`), one for the icon column on the chosen edge and one for the banner at the top right under the menu bar.

```swift
import AppKit
import SwiftUI
import Combine

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
public final class ReadingIconWindow {
    private let controller: ReadingController
    private let settings: () -> ReadingSettings
    private var iconPanel: NSPanel?
    private var bannerPanel: NSPanel?
    private var panelPanel: NSPanel?
    private var cancellables: Set<AnyCancellable> = []
    private var bannerTask: Task<Void, Never>?

    public init(controller: ReadingController, settings: @escaping () -> ReadingSettings) {
        self.controller = controller
        self.settings = settings
        controller.session.$state.sink { [weak self] state in self?.stateChanged(state) }
            .store(in: &cancellables)
    }

    public func show() {
        guard settings().showIcon else { hide(); return }
        let panel = iconPanel ?? makeIconPanel()
        iconPanel = panel
        reposition(panel)
        panel.orderFrontRegardless()
    }

    public func hide() {
        iconPanel?.orderOut(nil); bannerPanel?.orderOut(nil); panelPanel?.orderOut(nil)
    }

    /// Re-read settings: edge, visibility.
    public func refresh() { show() }

    private func makePanel(size: NSSize) -> NSPanel {
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func makeIconPanel() -> NSPanel {
        let panel = makePanel(size: NSSize(width: 70, height: 360))
        let view = ReadingIconView(controller: controller, session: controller.session,
                                   settings: settings(), onPanel: { [weak self] in self?.togglePanel() })
        panel.contentView = FirstClickHostingView(rootView: view)
        return panel
    }

    private func reposition(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let x = settings().iconEdge == .right ? frame.maxX - 70 - 6 : frame.minX + 6
        panel.setFrame(NSRect(x: x, y: frame.midY - 40, width: 70, height: 360), display: true)
    }

    private func stateChanged(_ state: ReadingState) {
        if state != .idle, iconPanel == nil || iconPanel?.isVisible == false { show() }
        bannerTask?.cancel()
        guard let text = ReadingIconStyle.banner(for: state, note: controller.note) else {
            bannerPanel?.orderOut(nil); return
        }
        let panel = bannerPanel ?? makePanel(size: NSSize(width: 300, height: 90))
        bannerPanel = panel
        panel.contentView = NSHostingView(rootView: ReadingBannerView(text: text))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrame(NSRect(x: f.maxX - 300 - 16, y: f.maxY - 100, width: 300, height: 90), display: true)
        }
        panel.orderFrontRegardless()
        // Messages that are information go away on their own; errors wait to be dismissed.
        if case .failed = state { return }
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(state == .loading ? 8 : 5))
            guard !Task.isCancelled else { return }
            self?.bannerPanel?.orderOut(nil)
        }
    }

    private func togglePanel() {
        if let panelPanel, panelPanel.isVisible { panelPanel.orderOut(nil); return }
        let panel = panelPanel ?? makePanel(size: NSSize(width: 340, height: 520))
        panelPanel = panel
        panel.contentView = FirstClickHostingView(rootView: ReadingPanelView(session: controller.session))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let x = settings().iconEdge == .right ? f.maxX - 340 - 84 : f.minX + 84
            panel.setFrame(NSRect(x: x, y: f.midY - 260, width: 340, height: 520), display: true)
        }
        panel.orderFrontRegardless()
    }
}
```

- [ ] **Step 4: Run to verify it passes, then look at it**

Run: `swift test --filter ReadingIconStateTests && swift build`
Expected: PASS and a clean build. (`ReadingIconStyle.banner`'s `.reading, .paused` branch is convoluted on purpose to keep one expression; if the test for `note: "Highlight only"` fails, simplify it to `return note.map { ReadingBannerText(title: "Highlight only", detail: $0 == "Highlight only" ? nil : $0) }` and re-run.)

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/UI/ReadingIconView.swift Sources/RawiCore/UI/ReadingPanelView.swift Sources/RawiCore/UI/ReadingIconWindow.swift Tests/RawiTests/ReadingIconStateTests.swift
git commit -m "feat(reading): floating icon, banner, controls and navigator panel"
```

---

### Task 12: Wire it into the app — hotkey, Services, dictation, Esc

**Files:**
- Modify: `Sources/Rawi/AppDelegate.swift` (properties near line 32/44; `startCommandHotkey` pattern at ~894; `controller.onStateChange` at ~310; cancel handling ~800; config reload ~1112)
- Modify: `Resources/Info.plist`
- Test: build, plus the manual checks in Task 13 (these are OS integrations with no seam worth faking)

**Interfaces:**
- Consumes: `ReadingController`, `ReadingIconWindow`, `AppleSpeechEngine`, `SystemTextSource`, `CarbonHotkeyMonitor`.

- [ ] **Step 1: Add the objects and the hotkey**

In `AppDelegate`, next to `commandMonitor`:

```swift
    private var readMonitor: CarbonHotkeyMonitor?
    private var reading: ReadingController!
    private var readingIcon: ReadingIconWindow!
    private var escMonitor: Any?
```

In `applicationDidFinishLaunching`, after `controller` and `mainWindow` exist:

```swift
        let engine = AppleSpeechEngine()
        reading = ReadingController(engine: engine, source: SystemTextSource()) { [weak self] in
            self?.config.reading ?? ReadingSettings()
        }
        readingIcon = ReadingIconWindow(controller: reading) { [weak self] in
            self?.config.reading ?? ReadingSettings()
        }
        readingIcon.show()
        mainWindow.reading.voices = engine.voices
        mainWindow.reading.playSample = { [weak self] voice in self?.playSample(voice, engine: engine) }
        mainWindow.reading.openAccessibility = { Permissions.requestAccessibilityPrompt() }
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        startReadHotkey(dictateKey: activeDictateKey)
```

Add the method, copied from `startCommandHotkey` and renamed:

```swift
    /// Read aloud, on its own Carbon registration like transform and command.
    private func startReadHotkey(dictateKey: HotkeyMatcher?) {
        readMonitor?.stop()
        readMonitor = nil
        guard case .keyCode(let code, let mods)? = HotkeyConfig.parse(config.readHotkey) else {
            log.warn("readHotkey “\(config.readHotkey)” is not a modifier+key combination; reading has no key.")
            return
        }
        if case .keyCode(let dc, let dm)? = dictateKey, dc == code, dm == mods {
            log.warn("readHotkey “\(config.readHotkey)” is the dictation hotkey; reading has no key until one changes.")
            return
        }
        let monitor = CarbonHotkeyMonitor(
            keyCode: nil, modifiers: [],
            transformKeyCode: code, transformModifiers: mods,
            onTransformPress: { MainActor.assumeIsolated { Task { await self.reading.toggleOrRead() } } })
        do { try monitor.start() } catch {
            log.warn("Read hotkey failed to register: \(error.localizedDescription)"); return
        }
        guard monitor.transformRegistered else {
            log.warn("Another app already owns \(config.readHotkey); change readHotkey in \(Config.configFile.path).")
            return
        }
        readMonitor = monitor
        log.info("Reading on \(config.readHotkey) (no permissions required)")
    }
```

Also call `startReadHotkey(dictateKey: activeDictateKey)` wherever `startCommandHotkey(dictateKey:)` is called on a config reload (search `startCommandHotkey(` and add the line after each), and add `|| reloaded.readHotkey != config.readHotkey` to the condition near line 1112 so changing the key restarts it. Call `readingIcon.refresh()` in the same reload path so edge and visibility changes apply.

- [ ] **Step 2: Pause for dictation, and stop on cancel**

In the existing `controller.onStateChange = { [weak self] state in ... }` closure add, as its first lines:

```swift
            if case .recording = state { self?.reading.setDictating(true) }
            else if case .idle = state { self?.reading.setDictating(false) }
```
(`.idle` is the state after insertion, so reading resumes after your words land.)

Esc: with Accessibility granted, a global monitor sees Esc without swallowing it. After creating the reading objects:

```swift
        escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                  let reading = self?.reading else { return }
            MainActor.assumeIsolated { if reading.session.state != .idle { reading.stop() } }
        }
```
Without Accessibility the global monitor receives nothing; the existing cancel hotkey covers that case. In the cancel handler (the closure passed as `onCancel` to the dictation hotkey monitors, near line 800) add `self.reading.stop()` when `reading.session.state` is not `.idle`.

- [ ] **Step 3: Services (right-click, Services, Read with Rawi)**

Add to `AppDelegate`:

```swift
    /// The Services menu entry. macOS hands the selected text over on the pasteboard.
    @objc func readSelection(_ pboard: NSPasteboard, userData: String,
                             error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard config.reading.servicesItem, let text = pboard.string(forType: .string), !text.isEmpty else { return }
        Task { @MainActor in await self.reading.readSelection(text) }
    }

    private func playSample(_ voice: SpeechVoice, engine: AppleSpeechEngine) {
        let line = voice.language == .arabic
            ? "هذا ملخص قصير لما اتفقنا عليه في اجتماع التخطيط."
            : "The first goal is to simplify the first-run experience for new users."
        Task { @MainActor in
            engine.stop()
            _ = try? await engine.speak(line, voice: voice, speed: 1)
        }
    }
```

`Resources/Info.plist`, before the closing `</dict>`:

```xml
	<key>NSServices</key>
	<array>
		<dict>
			<key>NSMenuItem</key>
			<dict>
				<key>default</key>
				<string>Read with Rawi</string>
			</dict>
			<key>NSMessage</key>
			<string>readSelection</string>
			<key>NSPortName</key>
			<string>Rawi</string>
			<key>NSSendTypes</key>
			<array>
				<string>NSStringPboardType</string>
			</array>
		</dict>
	</array>
```

- [ ] **Step 4: Build, install and smoke-test**

Run: `swift build && swift test`
Expected: clean build, all tests pass.

Then build the app the way the project does (check the `Makefile`; `make` targets, for example `make app` or `make install`), launch it, and confirm: the menu bar shows Rawi, a grey Rawi icon sits on the right screen edge, and `pbs -update` followed by right-click on selected text in TextEdit shows Services, Read with Rawi.

- [ ] **Step 5: Commit**

```bash
git add Sources/Rawi/AppDelegate.swift Resources/Info.plist
git commit -m "feat(reading): hotkey, Services, pause for dictation, Esc to stop"
```

---

### Task 13: Real-world check

Per CLAUDE.md, synthetic text is not enough. This task changes no code unless it finds a bug; then use `superpowers:systematic-debugging`, write a failing test first, and fix.

**Files:**
- Create: `docs/superpowers/spikes/2026-12-01-reading-real-world-check.md`

- [ ] **Step 1: Run each case on the installed app and record what happened**

| # | Where | Do | Expect |
|---|---|---|---|
| 1 | TextEdit, a 3-paragraph English note | Press ⌃⌥R with nothing highlighted | Icon turns saffron and moves; banner "Getting the page…" then goes; reads from the top |
| 2 | TextEdit | Highlight the second paragraph's first sentence, press ⌃⌥R | Starts there, reads to the end |
| 3 | Safari or Chrome, a long article | ⌃⌥R | Reads the article (check what `AXManualAccessibility` gives; note if it fell back to select-all) |
| 4 | Preview, a text PDF | ⌃⌥R | Reads the page text |
| 5 | Preview, a scanned PDF | ⌃⌥R | Banner "Nothing to read here" |
| 6 | A page with the same sentence twice | Highlight the second one | Starts at the right one, or says it started at the first |
| 7 | An Arabic page | ⌃⌥R | Arabic voice, no English voice, icon unaffected |
| 8 | Any | Right-click a highlight, Services, Read with Rawi | Reads from the highlight (to the end if Accessibility is on) |
| 9 | Any, Accessibility off in System Settings | Same | Reads only the highlight and the banner says why |
| 10 | While reading | Hold the dictate key and speak | Reading pauses, icon grey; resumes after the text lands |
| 11 | While reading | Press Esc; press ⌃⌥R twice | Esc stops; ⌃⌥R pauses then resumes |
| 12 | While reading | Open the panel from the strip, click a later paragraph | Jumps there |
| 13 | History | Open History | Dictations before and after look the same; reading did not touch the clipboard afterwards (paste something you copied before) |

- [ ] **Step 2: Write the results**

Record pass/fail and a line of detail per case in the file above, including which apps gave Accessibility text and which needed the clipboard fallback. For each failure, write a failing test that reproduces it where one can exist (a plan or locator case), fix it, and note the commit.

- [ ] **Step 3: Update the project docs**

Add a "Read aloud" section to `README.md` (the shortcut, the icon, Services, natural voice download) and a line to `roadmap.md` noting what is deliberately not in version one (mixed-language pages, OCR, saving audio, cloud voices).

- [ ] **Step 4: Commit**

```bash
git add docs README.md roadmap.md
git commit -m "docs: reading real-world check, README and roadmap"
```

---

### Task 14: Natural English voice (only if the spike passed)

Skip this task if Task 1 recorded `Decision: Apple-only for version one`. Everything above already works with Apple voices.

**Files:**
- Create: `Sources/RawiCore/Reading/KokoroEngine.swift`
- Test: `Tests/RawiTests/FallbackSpeechEngineTests.swift`
- Modify: `Sources/Rawi/AppDelegate.swift`, `Sources/RawiCore/UI/ReadingView.swift` wiring (`downloadNatural`, `naturalInstalled`)

**Interfaces:**
- Consumes: `SpeechEngine`, `SpeechVoice`, `ToolBinary` (the existing helper that finds `whisper-cli`; read `Sources/RawiCore/Transcribe/ToolBinary.swift` first and reuse its lookup), the tool and model paths recorded in the spike doc.
- Produces: `KokoroEngine: SpeechEngine`, and `FallbackSpeechEngine(primary:fallback:onFallback:)`: it tries the natural engine for English and drops to the Apple engine, once and loudly, if the natural one throws.

- [ ] **Step 1: Write the failing test for the fallback (the CLI itself is checked by ear)**

```swift
import Testing
@testable import RawiCore

@MainActor
@Suite("Fallback speech engine") struct FallbackSpeechEngineTests {
    final class Failing: SpeechEngine {
        var voices: [SpeechVoice] { [SpeechVoice(id: "h", name: "Heart", language: .english, isNatural: true)] }
        struct Boom: Error {}
        func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome { throw Boom() }
        func pause() {}; func resume() {}; func stop() {}
    }

    @Test("when the natural voice throws, the Apple voice says the sentence and the user is told") func falls() async throws {
        let apple = FakeSpeechEngine()
        var told = 0
        let engine = FallbackSpeechEngine(primary: Failing(), fallback: apple) { told += 1 }
        let natural = engine.voices.first { $0.isNatural }!
        async let outcome = engine.speak("Hello.", voice: natural, speed: 1)
        await settle()
        apple.finishCurrent()
        #expect(try await outcome == .finished)
        #expect(apple.spoken == ["Hello."])
        #expect(told == 1)
    }

    @Test("Arabic always goes straight to the Apple engine") func arabic() async throws {
        let apple = FakeSpeechEngine()
        let engine = FallbackSpeechEngine(primary: Failing(), fallback: apple) {}
        let majed = apple.voices.first { $0.language == .arabic }!
        async let outcome = engine.speak("مرحبا.", voice: majed, speed: 1)
        await settle()
        apple.finishCurrent()
        _ = try await outcome
        #expect(apple.spoken == ["مرحبا."])
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `swift test --filter FallbackSpeechEngineTests`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

`KokoroEngine` shells out to the tool the spike chose, writes a WAV to a temp directory, plays it with `AVAudioPlayer`, and caches the next sentence's file for `prepare`. Use the exact command line from the spike doc; the shape is:

```swift
import AVFoundation

/// The natural English voice, run as a command-line tool the way whisper-cli is.
@MainActor
public final class KokoroEngine: NSObject, SpeechEngine, AVAudioPlayerDelegate {
    private let tool: URL
    private let modelDirectory: URL
    private var player: AVAudioPlayer?
    private var continuation: CheckedContinuation<SpeechOutcome, Never>?
    private var cache: [String: URL] = [:]
    private var inFlight: [String: Task<URL, Error>] = [:]

    public init(tool: URL, modelDirectory: URL) {
        self.tool = tool; self.modelDirectory = modelDirectory
    }

    public var voices: [SpeechVoice] {
        // Names come from the spike doc, after the user's listening test.
        [SpeechVoice(id: "af_heart", name: "Heart", language: .english, isNatural: true),
         SpeechVoice(id: "af_bella", name: "Bella", language: .english, isNatural: true),
         SpeechVoice(id: "am_michael", name: "Michael", language: .english, isNatural: true),
         SpeechVoice(id: "bf_emma", name: "Emma", language: .english, isNatural: true)]
    }

    public func prepare(_ text: String, voice: SpeechVoice) {
        guard cache[text] == nil, inFlight[text] == nil else { return }
        inFlight[text] = Task { try await self.synthesise(text, voice: voice) }
    }

    public func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        let file: URL
        if let ready = cache[text] { file = ready }
        else if let pending = inFlight[text] { file = try await pending.value }
        else { file = try await synthesise(text, voice: voice) }
        let player = try AVAudioPlayer(contentsOf: file)
        player.enableRate = true
        player.rate = Float(speed)
        player.delegate = self
        self.player = player
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            player.play()
        }
    }

    public func pause() { player?.pause() }
    public func resume() { player?.play() }
    public func stop() {
        player?.stop()
        resolve(.stopped)
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        MainActor.assumeIsolated { self.resolve(flag ? .finished : .stopped) }
    }

    private func resolve(_ outcome: SpeechOutcome) {
        let c = continuation; continuation = nil
        c?.resume(returning: outcome)
    }

    private func synthesise(_ text: String, voice: SpeechVoice) async throws -> URL {
        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("rawi-read-\(UUID().uuidString).wav")
        let process = Process()
        process.executableURL = tool
        // Replace with the exact arguments recorded in the spike doc, for example:
        process.arguments = ["--model", modelDirectory.path, "--voice", voice.id, "--text", text, "--out", out.path]
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { p in
                p.terminationStatus == 0 ? c.resume() : c.resume(throwing: NSError(domain: "Kokoro", code: Int(p.terminationStatus)))
            }
            do { try process.run() } catch { c.resume(throwing: error) }
        }
        cache[text] = out
        inFlight[text] = nil
        return out
    }
}

/// Natural voice for English, Apple for everything else, and Apple again if the
/// natural one fails, with one word to the user rather than silence.
@MainActor
public final class FallbackSpeechEngine: SpeechEngine {
    private let primary: SpeechEngine
    private let fallback: SpeechEngine
    private let onFallback: () -> Void
    private var active: SpeechEngine

    public init(primary: SpeechEngine, fallback: SpeechEngine, onFallback: @escaping () -> Void) {
        self.primary = primary; self.fallback = fallback; self.onFallback = onFallback
        self.active = fallback
    }

    public var voices: [SpeechVoice] { fallback.voices + primary.voices }

    public func prepare(_ text: String, voice: SpeechVoice) {
        if voice.isNatural { primary.prepare(text, voice: voice) }
    }

    public func speak(_ text: String, voice: SpeechVoice, speed: Double) async throws -> SpeechOutcome {
        guard voice.isNatural, voice.language == .english else {
            active = fallback
            return try await fallback.speak(text, voice: voice, speed: speed)
        }
        active = primary
        do {
            return try await primary.speak(text, voice: voice, speed: speed)
        } catch {
            onFallback()
            active = fallback
            let apple = fallback.voices.first { $0.language == .english } ?? voice
            return try await fallback.speak(text, voice: apple, speed: speed)
        }
    }

    public func pause() { active.pause() }
    public func resume() { active.resume() }
    public func stop() { primary.stop(); fallback.stop() }
}
```

In `AppDelegate`, build `FallbackSpeechEngine(primary: KokoroEngine(...), fallback: AppleSpeechEngine()) { [weak self] in self?.reading... }` only when the tool and models exist on disk, otherwise keep the plain `AppleSpeechEngine`. Set `mainWindow.reading.naturalInstalled` from the same check, and make `downloadNatural` fetch the files the spike doc lists into `Config.supportDirectory/models/` with progress published to `naturalProgress`. Surface "Switched to the Apple voice" as a banner via the `onFallback` closure.

- [ ] **Step 4: Run to verify it passes, then listen**

Run: `swift test --filter FallbackSpeechEngineTests && swift build`
Expected: PASS, clean build. Then play the four voices from the Reading screen and confirm they sound like the spike.

- [ ] **Step 5: Commit**

```bash
git add Sources/RawiCore/Reading/KokoroEngine.swift Tests/RawiTests/FallbackSpeechEngineTests.swift Sources/Rawi/AppDelegate.swift
git commit -m "feat(reading): natural English voice with Apple fallback"
```

---

## Self-Review

**Spec coverage.** Floating icon with idle/working/paused/dictating/finished/needs-you, mark motion, control strip, counter: Task 11. Banner top right, auto-dismiss: Task 11. Optional panel with now-reading, time left, jump list, off by default: Tasks 4 (`autoPanel`), 11. Reading screen under Destinations, ⌘9, Settings ⌘10, shortcut with clash offer, voices with samples/download, speed, skip, highlight mode, icon edge, switches, Accessibility row: Task 10. Triggers: icon (Task 11), shortcut and Esc/cancel and dictation pause (Task 12), Services with and without Accessibility (Tasks 9, 12). Start point rules and the repeated-sentence note: Tasks 3, 8. Language detected once, Arabic never gets an English voice: Tasks 2, 5. Apple floor, Kokoro natural, opt-in 300 MB, fallback with a message: Tasks 7, 14. Config `readHotkey` and reading block: Task 4. Spike first: Task 1. Real documents and History check: Task 13. Out of scope items (mixed language, OCR, audio files, cloud voices) appear only in the roadmap note.

**Placeholder scan.** Two spots are intentionally resolved by the spike rather than guessed: the Kokoro CLI arguments and download URLs (Task 14 says to copy them from the spike doc), and the final natural voice names (Task 1 step 4). Both are named, bounded and have a place the answer is written down.

**Type consistency.** `ReadingLanguage`, `ReadingPlan`, `ReadingSentence.range` (Character offsets), `SpeechVoice`, `SpeechOutcome`, `SpeechEngine.speak(_:voice:speed:)` and `prepare`, `ReadingSession.start(plan:from:onlyThat:)`, `togglePause`, `next(unit:)`, `previous(unit:)`, `jump(toSentence:)`, `setDictating`, `ReadingController.toggleOrRead/readPage/readSelection/stop/setDictating`, `PageText(text:highlight:highlightHint:)`, `PageStarter.start(page:plan:mode:)`, and `ReadingSettings` fields are used with the same names in every task that touches them.

**Known risks to watch while executing.** Swift 6 strict concurrency may need small `@MainActor`/`nonisolated` adjustments in `AppleSpeechEngine` and `KokoroEngine` delegate callbacks; the build step in each task catches this. The `ReadingView` voice list shows only voices from the engine, so Arabic voices that are not installed will not appear until the user adds them in System Settings (the banner says so).

# Read aloud (text to speech) — design

Status: design approved on the canvas (https://claude.ai/artifact/QWFSrwp3qdkNhiW1QipwnG, version 16). Implementation plan not yet written.

## Goal

People who read many documents understand more when they listen and read together. Rawi already turns speech into text in any app. This adds the reverse: Rawi reads the page, or a highlight and everything after it, aloud, in any app, in a human voice, for free, on this Mac.

## Scope of version one

- English and Arabic documents. Never mixed within one document. English is the priority.
- Start points: no highlight reads from the top. A highlight is the start point and reading continues to the end of the page (setting: "to the end" or "only itself").
- Triggers: the floating Rawi icon, the shortcut (default ⌃⌥R, a Carbon hotkey, no permission), and right-click, Services, "Read with Rawi".
- Voices: Apple voices as the floor; Kokoro as the natural English voice (opt-in download, about 300 MB). Arabic uses Apple Arabic voices only.
- Not in version one: mixed-language pages, OCR for scanned PDFs, saving audio to a file, cloud voices (Groq Orpheus, ElevenLabs) as engines.

## Experience (as approved on the canvas)

**Floating icon.** One small Rawi mark on a screen edge (left or right, setting). Always dark so it never disappears over a white page. Idle it is quiet grey; a click reads the page. While working (getting the page, reading) it uses Rawi's own mark motion from `MarkMotion`: the waveform flattens and one bump travels along it. Saffron (brand orange) while reading; grey while dictation has the microphone; verdigris when finished; clay when it needs the user. Clicking it while reading opens a slim vertical control strip: play/pause, previous, next, speed, panel toggle, close, with a sentence counter.

**Banner.** Messages (getting the page, highlight only, natural voice offer, finished, errors) appear as a small banner at the top right of the screen, like a macOS notification, and go away on their own. They never sit over the text being read.

**Panel (optional, off by default).** Opens from the control strip. Shows the sentence being read, time left, a "Jump to" list of the page's paragraphs (done, current, upcoming), and speed. It exists because many apps do not let Rawi highlight text in place, so the panel is the one thing that always works. In-place highlight is best effort.

**Reading screen.** A new item in the main window rail, directly under Destinations in the Customize group, built from the existing `RowGroup`, section card, `Row` and `HotkeyField` pieces. It holds the read-aloud shortcut (with the existing clash offer "Swap them / Keep as it was"), English and Arabic voices with samples and downloads, default speed, skip unit, highlight behaviour, icon edge, switches (icon, panel, in-app highlight, pause while dictating, Services item), and an Accessibility status row. Settings moves to ⌘10.

**Behaviour rules.**
- ⌃⌥R pauses and resumes. Esc stops, and is never swallowed.
- Right-click, Services, Read with Rawi always restarts from the new highlight. Without Accessibility it reads only the highlight and says so; with it, reading continues to the end.
- Holding the dictate key pauses the reader and resumes it afterward.
- Language is detected once per read with the existing `LanguageDetector`. Arabic stays Arabic: same text, an Arabic voice, no translation. English natural voices are never used for Arabic.
- Until the natural voice is installed, Apple voices read and the download is offered once. If the natural voice fails mid-page, reading continues with an Apple voice and says so.
- Errors name the fix: no Accessibility, nothing to read, no Arabic voice installed.

## Architecture

New `Reading/` folder in RawiCore.

- `TextSource`: returns `(fullText, startOffset)`. Accessibility first (focused element text and selected range, `AXManualAccessibility`). Fallback: select all, copy, restore the clipboard, then locate the highlight in the copied text.
- `ReadingPlan` (pure): splits sentences and paragraphs, detects language once, chooses the voice, applies skip and start-from-sentence rules. Fully unit-tested.
- `SpeechEngine` protocol with `AppleSpeechEngine` (Arabic and fallback) and `KokoroEngine` (English natural). Same interface leaves room for cloud engines later.
- `ReadingSession`: plays one sentence ahead; pause, resume, skip, speed, stop; publishes the current sentence and progress.
- UI: `ReadingIcon` window (sibling of the pill, always dark), `ReadingBanner`, optional `ReadingPanel`, `ReadingView` (rail screen), Services provider "Read with Rawi".
- Config: `readHotkey` (default `ctrl+option+r`), icon edge, speed, skip unit, highlight mode, switches.

## Risk and first step

Kokoro needs an on-device ML runtime and Rawi has no dependencies today. Step one of the plan is a spike: a listening test of the voice and a check that it runs on the user's Mac. If it does not, version one ships Apple-only with the same interface. Voice names on the canvas are placeholders until that test.

## Testing

Tests first (CLAUDE.md). `ReadingPlan` and `TextSource` offset matching get unit tests, including repeated sentences and Arabic. Before shipping, run on real documents in real apps (a PDF, a web page, a text editor, an Arabic page), not only synthetic text. Mind the Groq free tier: reading uses no network.

## Open questions

- Final natural-voice names and which Apple Arabic voices to recommend, after the listening test.
- Whether Services works without Accessibility in every target app (to be checked in the spike).

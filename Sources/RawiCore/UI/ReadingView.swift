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
    public var openVoiceSettings: (() -> Void)?
    public var settings: SettingsViewModel?
    public init() {}

    /// The Get natural voices row only shows when a download is wired up: a button
    /// that does nothing is worse than no button.
    public var offersNatural: Bool { downloadNatural != nil && !naturalInstalled }

    /// The permission can change while the screen is open elsewhere, so the view
    /// re-reads it each time it appears.
    public func refreshAccessibility() {
        accessibilityGranted = Permissions.current().accessibility
    }
}

/// The Reading screen's words that carry a promise, kept where tests can read them.
enum ReadingScreenText {
    /// The Services entry is declared in the app's Info.plist, so Rawi can refuse
    /// it but cannot remove it; only System Settings can.
    static let servicesTitle = "Allow Read with Rawi from Services"
    static let servicesHelp = "To hide it from the menu, turn it off in System Settings, Keyboard, "
        + "Keyboard Shortcuts, Services."
    /// In-place highlighting isn't built yet; a switch that does nothing stays hidden.
    static let showsInAppHighlight = false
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
        .onAppear { model.refreshAccessibility() }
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
            if language == .english, model.offersNatural {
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
            if all.isEmpty {
                missingVoice(language)
            } else {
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
                            .accessibilityAddTraits(voice.name == selected ? .isSelected : [])
                            Spacer()
                            Button { model.playSample?(voice) } label: {
                                Text("Play sample").font(.system(size: TypeScale.small))
                                    .foregroundStyle(c(.bone)).padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: Radius.control).fill(c(.surface))
                                        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(c(.edge))))
                            }.buttonStyle(.plain)
                            .accessibilityLabel("Play sample, \(voice.name)")
                        }
                    }
                }
            }
            }
        }
    }

    private func missingVoice(_ language: ReadingLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if language == .arabic {
                Text("No Arabic voice installed.").font(.system(size: TypeScale.body))
                    .foregroundStyle(c(.clay))
                Text("Add one in System Settings, Accessibility, Spoken Content.")
                    .font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
                Button { model.openVoiceSettings?() } label: {
                    Text("Open Settings").font(.system(size: TypeScale.small))
                        .foregroundStyle(c(.bone)).padding(.horizontal, 11).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: Radius.control).fill(c(.surface))
                            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(c(.edge))))
                }.buttonStyle(.plain)
            } else {
                Text("No English voice installed.").font(.system(size: TypeScale.body))
                    .foregroundStyle(c(.bone))
                Text("Add one in System Settings, Accessibility, Spoken Content.")
                    .font(.system(size: TypeScale.small)).foregroundStyle(c(.faint))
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
            if ReadingScreenText.showsInAppHighlight {
                toggle("Highlight in the app too",
                       "Only in apps that let Rawi see their text. The panel never depends on it.", \.inAppHighlight)
            }
            toggle("Pause while I dictate",
                   "Holding the dictate key pauses the reader and resumes it after.", \.pauseWhileDictating)
            toggle(ReadingScreenText.servicesTitle, ReadingScreenText.servicesHelp, \.servicesItem)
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
                    .accessibilityAddTraits(o.on ? .isSelected : [])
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
            Toggle(title, isOn: Binding(get: { settings.config.reading[keyPath: key] },
                                     set: { settings.config.reading[keyPath: key] = $0; settings.save() }))
                .labelsHidden().tint(c(.saffron))
        }
    }
}

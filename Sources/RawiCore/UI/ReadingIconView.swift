import Foundation
import SwiftUI

public enum ReadingIconTone: Equatable, Sendable { case idle, working, paused, dictating, finished, needsYou }

public struct ReadingBannerText: Equatable, Sendable {
    public let title: String
    public let detail: String?

    public init(title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }
}

/// Everything the floating icon decides, as plain values, so the views only draw.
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
            return note.map(split)
        case .idle: return nil
        }
    }

    /// Errors wait for the user; everything else goes away on its own.
    public static func bannerIsSticky(_ state: ReadingState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    /// A note's first sentence is the title and the rest is the detail.
    private static func split(_ note: String) -> ReadingBannerText {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let stop = trimmed.range(of: ". ") else {
            return ReadingBannerText(title: trimmed, detail: nil)
        }
        let title = String(trimmed[..<stop.lowerBound])
        let rest = String(trimmed[stop.upperBound...]).trimmingCharacters(in: .whitespaces)
        return ReadingBannerText(title: title, detail: rest.isEmpty ? nil : rest)
    }

    // MARK: - Controls

    /// The speeds the strip steps through, all inside `ReadingSettings.speedRange`.
    public static let speedSteps: [Double] = [0.75, 1, 1.25, 1.5, 2, 3]

    public static func nextSpeed(after speed: Double) -> Double {
        let next = speedSteps.first { $0 > speed + 0.001 } ?? speedSteps[0]
        let range = ReadingSettings.speedRange
        return min(max(next, range.lowerBound), range.upperBound)
    }

    public struct SpeedChip: Equatable, Sendable {
        public let speed: Double
        public let label: String
        public let selected: Bool
    }

    /// The panel's speed row: every step, the one in use marked.
    public static func speedChips(current: Double) -> [SpeedChip] {
        speedSteps.map { SpeedChip(speed: $0, label: speedLabel($0), selected: abs($0 - current) < 0.001) }
    }

    public static func speedLabel(_ speed: Double) -> String {
        String(format: "%g", speed) + "×"
    }

    public static func counter(position: Int, count: Int) -> String {
        guard count > 0 else { return "0/0" }
        return "\(min(position + 1, count))/\(count)"
    }

    /// Roughly 15 characters a second at 1×. It is a hint, not a promise.
    public static func timeLeft(characters: Int, speed: Double) -> String {
        let seconds = Double(characters) / 15 / max(speed, 0.5)
        return seconds < 45 ? "Under a minute left" : "About \(Int((seconds / 60).rounded())) min left"
    }

    public static func paragraphLabel(_ text: String, words limit: Int = 7) -> String {
        let words = text.split(separator: " ")
        return words.prefix(limit).joined(separator: " ") + (words.count > limit ? "…" : "")
    }
}

/// What the icon panel shares between the window and the view.
@MainActor
final class ReadingIconModel: ObservableObject {
    @Published var motion = MarkMotion.rest
    @Published var stripOpen = false
}

/// The Rawi mark, 54pt in a dark rounded square. Always dark: it floats over
/// other people's windows.
struct ReadingIconView: View {
    @ObservedObject var controller: ReadingController
    @ObservedObject var session: ReadingSession
    @ObservedObject var model: ReadingIconModel
    var settings: () -> ReadingSettings
    var onPanel: () -> Void

    private func p(_ t: ColorToken) -> Color { RawiColors.pill(t) }

    var body: some View {
        VStack(spacing: 8) {
            Button(action: tap) {
                ZStack(alignment: .bottom) {
                    RawiMarkShape(motion: model.motion)
                        .stroke(p(ReadingIconStyle.color(ReadingIconStyle.tone(for: session.state))),
                                style: RawiMarkShape.stroke(for: 30))
                        .frame(width: 30, height: 30)
                        .frame(width: 54, height: 54)
                    if session.state == .reading || session.state == .paused {
                        ZStack(alignment: .leading) {
                            Capsule().fill(p(.edge))
                            Capsule().fill(p(.saffron)).frame(width: 34 * progress)
                        }
                        .frame(width: 34, height: 3).padding(.bottom, 7)
                        .accessibilityHidden(true)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.ink))
                    .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.edge))))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(active ? "Rawi reading controls" : "Read this page with Rawi")

            if model.stripOpen && active { strip }
        }
        .padding(8)
        .fixedSize()
    }

    private var active: Bool {
        session.state == .reading || session.state == .paused || session.state == .pausedForDictation
    }

    private var progress: Double {
        guard !session.queue.isEmpty else { return 0 }
        return Double(session.position) / Double(session.queue.count)
    }

    private func tap() {
        if active { model.stripOpen.toggle(); return }
        switch session.state {
        case .loading: return
        case .failed: controller.stop()
        default: Task { await controller.readPage() }
        }
    }

    private var strip: some View {
        VStack(spacing: 4) {
            button(session.state == .paused ? "play.fill" : "pause.fill", fill: true,
                   label: session.state == .paused ? "Resume" : "Pause") { session.togglePause() }
            button("backward.end.fill", label: "Previous") { session.previous(unit: settings().skip) }
            button("forward.end.fill", label: "Next") { session.next(unit: settings().skip) }
            Text(ReadingIconStyle.counter(position: session.position, count: session.queue.count))
                .font(.system(size: TypeScale.micro).monospaced()).foregroundStyle(p(.muted))
                .accessibilityLabel("Sentence \(ReadingIconStyle.counter(position: session.position, count: session.queue.count))")
            Button { session.speed = ReadingIconStyle.nextSpeed(after: session.speed) } label: {
                Text(ReadingIconStyle.speedLabel(session.speed))
                    .font(.system(size: TypeScale.small, weight: .semibold).monospaced())
                    .foregroundStyle(p(.bone)).frame(width: 40, height: 32)
                    .background(RoundedRectangle(cornerRadius: Radius.control).fill(p(.surface))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(p(.edge))))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Speed \(ReadingIconStyle.speedLabel(session.speed))")
            button("list.bullet", label: "Show or hide the reading panel", action: onPanel)
            button("xmark", label: "Stop reading") { controller.stop() }
        }
        .padding(7).frame(width: 54)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.ink))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.edge))))
    }

    private func button(_ symbol: String, fill: Bool = false, label: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: TypeScale.heading))
                .foregroundStyle(fill ? p(.ink) : p(.muted))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: Radius.control).fill(fill ? p(.saffron) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The message that appears at the top right, like a macOS notification. It sits
/// away from the text being read. A click dismisses it.
struct ReadingBannerView: View {
    let text: ReadingBannerText
    var onDismiss: () -> Void = {}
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
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Dismiss")
    }
}

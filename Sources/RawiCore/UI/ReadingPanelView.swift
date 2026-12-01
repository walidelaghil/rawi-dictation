import SwiftUI

/// Not a copy of the page. It shows the sentence being read, the time left, and
/// the page's paragraphs to jump between. Many apps do not let Rawi highlight in
/// place, so this is the one view that always works.
struct ReadingPanelView: View {
    @ObservedObject var session: ReadingSession
    private func p(_ t: ColorToken) -> Color { RawiColors.pill(t) }

    private var plan: ReadingPlan? { session.plan }

    private var left: String {
        guard let plan else { return "" }
        let chars = session.queue.dropFirst(session.position)
            .reduce(0) { $0 + plan.sentences[$1].text.count }
        return ReadingIconStyle.timeLeft(characters: chars, speed: session.speed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Reading").font(.system(size: TypeScale.heading, weight: .semibold)).foregroundStyle(p(.bone))
                Text(left).font(.system(size: TypeScale.small)).foregroundStyle(p(.faint))
            }
            speedRow
            if let plan, let index = session.currentSentence, index < plan.sentences.count {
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
        .padding(16).frame(width: 340, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(p(.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(p(.edge))))
        // Arabic stays Arabic, right to left as written.
        .environment(\.layoutDirection, plan?.language == .arabic ? .rightToLeft : .leftToRight)
    }

    /// Speed, one tap per step, bound to the session (the next sentence uses it).
    private var speedRow: some View {
        HStack(spacing: 6) {
            ForEach(ReadingIconStyle.speedChips(current: session.speed), id: \.speed) { chip in
                Button { session.speed = chip.speed } label: {
                    Text(chip.label).font(.system(size: TypeScale.small, weight: chip.selected ? .semibold : .regular)
                        .monospacedDigit())
                        .foregroundStyle(chip.selected ? p(.saffron) : p(.faint))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: Radius.control)
                            .fill(chip.selected ? p(.saffron).opacity(0.14) : .clear))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control)
                            .strokeBorder(chip.selected ? p(.saffron).opacity(0.45) : p(.edge)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Speed \(chip.label)")
                .accessibilityAddTraits(chip.selected ? .isSelected : [])
            }
        }
        // Numbers read left to right even on an Arabic page.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func paragraphRow(plan: ReadingPlan, paragraph: Int, current: Int) -> some View {
        let first = plan.firstSentence(ofParagraph: paragraph) ?? 0
        let label = ReadingIconStyle.paragraphLabel(plan.sentences[first].text)
        let done = paragraph < current
        let now = paragraph == current
        let mark = now ? "▶" : (done ? "✓" : "\(paragraph + 1)")
        return Button { session.jump(toSentence: first) } label: {
            HStack(spacing: 10) {
                Text(mark).font(.system(size: TypeScale.small).monospaced())
                    .foregroundStyle(now ? p(.saffron) : (done ? p(.verdigris) : p(.faint)))
                    .frame(width: 18)
                Text(label).font(.system(size: TypeScale.body))
                    .foregroundStyle(done ? p(.faint) : p(.bone))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: Radius.control)
                .fill(now ? p(.saffron).opacity(0.14) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Jump to paragraph \(paragraph + 1): \(label)")
    }
}

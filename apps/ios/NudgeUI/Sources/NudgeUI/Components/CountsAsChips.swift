import SwiftUI

/// "What did you do?": the seven kinds as chips, pick one (board "Exploring · F4 promises", Round 2 e, option B,
/// picked 2026-12-07). Each is its icon and word on white; the picked one turns ink with a tick. No star numbers while
/// choosing (F7): the stars show in the done pill afterwards. The chips wrap onto as many lines as they need.
public struct CountsAsChips: View {
    @Binding var selection: CountsAs?

    public init(selection: Binding<CountsAs?>) { _selection = selection }

    public var body: some View {
        ChipFlow(spacing: 7) {
            ForEach(CountsAs.allCases, id: \.self) { kind in
                let picked = selection == kind
                Button {
                    selection = kind
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: picked ? "checkmark" : kind.systemImage)
                            .font(NudgeFont.body(12, .bold, relativeTo: .caption)).accessibilityHidden(true)
                        Text(kind.title).font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
                    }
                    .foregroundStyle(picked ? Color.white : NudgeColor.ink)
                    .padding(.horizontal, 11).frame(minHeight: 36)
                    .background(picked ? NudgeColor.night : NudgeColor.paper, in: Capsule())
                    .overlay(Capsule().strokeBorder(picked ? .clear : NudgeColor.line))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }
}

/// Lays chips out left to right, starting a new line when the next one doesn't fit.
private struct ChipFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = place(subviews, width: width)
        let height = frames.map(\.maxY).max() ?? 0
        let used = frames.map(\.maxX).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each chip's frame: at its own size (no wider than a line), on the current line if it fits, else the next.
    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}

/// Before a pick and with Meet up picked, as on the board.
struct CountsAsChipsStates: View {
    @State private var picked: CountsAs? = .meetUp

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            CountsAsChips(selection: .constant(nil))
            CountsAsChips(selection: $picked)
        }
    }
}

#Preview("Counts as chips") {
    CountsAsChipsStates().padding(NudgeSpace.l).background(NudgeColor.background)
}

#Preview("Counts as chips, dark") {
    CountsAsChipsStates().padding(NudgeSpace.l).background(NudgeColor.background).preferredColorScheme(.dark)
}

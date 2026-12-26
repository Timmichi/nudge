import SwiftUI

/// The maroon label a bubble wears when its day is today or has gone by: "Due today", "1 day late" (spec 008; board
/// "Flame rules, every step").
struct BubbleLabel: View {
    let words: String

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(NudgeFont.body(12, .bold, relativeTo: .caption)).foregroundStyle(NudgeColor.onFill)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, NudgeSpace.xs)
            .background(NudgeColor.maroonFill, in: Capsule())
    }
}

/// What to say to a friend who's due ("Maybe ask about the new job"), under the title of a bubble wearing a label. Two
/// lines, and never narrower than "Maybe ask about": the smallest circle would cut the second line short.
struct BubbleSuggestion: View {
    let words: String
    @ScaledMetric(relativeTo: .caption2) private var minWidth: CGFloat = 116

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(NudgeFont.body(13, .semibold, relativeTo: .caption2)).foregroundStyle(NudgeColor.inkSoft)
            .lineLimit(2)
            .frame(minWidth: minWidth, alignment: .leading)
    }
}

/// Bubbles whose day is today or gone by: a friend to catch up with, with and without a suggestion, a promise, and the
/// longest name a title takes.
public struct BubbleLabelStates: View {
    public enum Part: Sendable { case short, long }
    let part: Part

    public init(_ part: Part = .short) { self.part = part }

    public var body: some View {
        switch part {
        case .short:
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                BubbleView(Self.catchUp("Leo", label: "Due today", suggestion: "Maybe ask about the new job"))
                BubbleView(Self.catchUp("Leo", label: "1 day late", suggestion: nil))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                BubbleView(Self.promise)
            }
        case .long:
            BubbleView(
                Self.catchUp(
                    "Christopher-James", label: "2 days late",
                    suggestion: "Maybe ask how the move to Vancouver went with the two dogs and the piano"))
        }
    }

    private static func catchUp(_ name: String, label: String, suggestion: String?) -> Bubble {
        var bubble = Bubble(
            id: "\(name)-\(label)", kind: .rhythm, eyebrow: "Nudge", title: "Catch up with \(name)",
            subline: suggestion,
            stars: 40,
            person: .init(name: name, photo: name == "Leo" ? SampleFace.named("leo") : nil))
        bubble.label = label
        bubble.starsUpTo = true
        return bubble
    }

    private static let promise: Bubble = {
        var bubble = Bubble(
            id: "call", kind: .promise, eyebrow: "Promise", title: "Call Leo", stars: 30,
            person: .init(name: "Leo", photo: SampleFace.named("leo")))
        bubble.label = "Due today"
        return bubble
    }()
}

#Preview("Due and late") { BubbleLabelStates().padding(40).background(NudgeColor.sky) }
#Preview("Due and late, dark") {
    BubbleLabelStates().padding(40).background(NudgeColor.sky).preferredColorScheme(.dark)
}
#Preview("Late, long name") { BubbleLabelStates(.long).padding(40).background(NudgeColor.sky) }

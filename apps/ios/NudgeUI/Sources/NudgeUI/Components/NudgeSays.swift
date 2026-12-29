import SwiftUI

/// The little alien, Nudge, standing beside words. Drawn small: 22 pt tall on a bubble, 25 in its "from" line, 32
/// beside the suggestion on a due friend's sheet.
struct LittleNudge: View {
    @ScaledMetric private var height: CGFloat

    init(height: CGFloat) { _height = ScaledMetric(wrappedValue: height, relativeTo: .caption2) }

    var body: some View {
        Image("nudge-alien", bundle: .module).resizable().scaledToFit().frame(height: height)
    }
}

/// The small line of a nudge you can leave alone: "from (Nudge) · optional" (board "Today's bubbles, at their longest",
/// approved 2026-12-26).
struct FromNudge: View {
    var body: some View {
        HStack(spacing: NudgeSpace.xs) {
            Text("from").font(NudgeFont.body(12.5, .bold, relativeTo: .caption2)).foregroundStyle(NudgeColor.blueText)
            LittleNudge(height: 25)
            Text("· optional").font(NudgeFont.body(12.5, .semibold, relativeTo: .caption2))
                .foregroundStyle(NudgeColor.inkSoft)
        }
        .fixedSize()
    }
}

/// What Nudge says under "Catch up" ("Ask about the new job"): the little alien, then its words on two lines at most.
struct NudgeSays: View {
    let words: String

    init(_ words: String) { self.words = words }

    var body: some View {
        HStack(spacing: 5) {
            LittleNudge(height: 22)
            TwoLines {
                WholeWords(words).font(NudgeFont.body(12.5, .semibold, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.inkSoft)
            }
        }
    }
}

/// Gives its words more width than offered when they'd need a third line. A bubble keeps its smallest circle, which
/// would otherwise wrap them into a tall, thin column. A title is at most 40 characters, so they always fit.
private struct TwoLines: Layout {
    private func size(_ words: LayoutSubview, offered: CGFloat?) -> CGSize {
        let oneLine = words.sizeThatFits(.unspecified)
        guard var width = offered, width < oneLine.width else { return oneLine }
        var size = words.sizeThatFits(ProposedViewSize(width: width, height: nil))
        while size.height > oneLine.height * 2.5 && width < oneLine.width {
            width += 4
            size = words.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
        return size
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { size($0, offered: proposal.width) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Today's bubbles as approved on 2026-12-26: due, promised and optional; what's late; and each at its longest.
public struct TodayBubbleStates: View {
    public enum Part: Sendable { case usual, late, long, longOptional, longWords }
    let part: Part

    public init(_ part: Part = .usual) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            switch part {
            case .usual:
                BubbleView(Self.catchUp("Leo", face: "leo", label: "Due today", says: "Ask about the new job"))
                BubbleView(
                    Bubble(
                        id: "call", kind: .promise, eyebrow: "Promise · Today, 7 PM", title: "Call", stars: 30,
                        person: .mom, reminds: true)
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
                BubbleView(Self.optional("Send a song for the drive", for: .sam))
            case .late:
                BubbleView(Self.catchUp("Leo", face: "leo", label: "1 day late", says: nil))
                BubbleView(Self.latePromise).frame(maxWidth: .infinity, alignment: .trailing)
                BubbleView(Self.yourWords)
            case .long:
                BubbleView(
                    Self.catchUp(
                        "Christopher-James", face: "noah", label: "12 days late",
                        says: "Ask how the thesis defense went last Fri"))
                BubbleView(
                    Bubble(
                        id: "couch", kind: .promise, eyebrow: "Promise · Today, 11:30 AM",
                        title: "Help carry the couch up to the apartment", stars: 50,
                        people: [
                            .init(name: "Alexandria Shah", photo: SampleFace.named("priya")), .sam, .leo,
                        ])
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            case .longOptional:
                BubbleView(
                    Self.optional(
                        "Send the photos from the birthday dinner",
                        for: .init(name: "Bartholomew-James", photo: SampleFace.named("sam"))))
            case .longWords:
                BubbleView(Self.optional("Congratulate Priya on the job", for: .priya))
                BubbleView(Self.catchUp("Leo", face: "leo", label: "Due today", says: "Say congratulations"))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                BubbleView(Self.optional("Practise antidisestablishmentarianism", for: .sam))
            }
        }
    }

    private static func catchUp(_ name: String, face: String, label: String, says: String?) -> Bubble {
        var bubble = Bubble(
            id: "\(name)-\(label)", kind: .rhythm, eyebrow: "Nudge", title: "Catch up", subline: says, stars: 40,
            person: .init(name: name, photo: SampleFace.named(face)))
        bubble.label = label
        bubble.nudgeSays = true
        bubble.starsUpTo = true
        return bubble
    }

    private static func optional(_ title: String, for person: Bubble.Person) -> Bubble {
        Bubble(id: title, kind: .justInTime, eyebrow: "Nudge", title: title, stars: 10, person: person)
    }

    private static let latePromise: Bubble = {
        var bubble = Bubble(id: "late", kind: .promise, eyebrow: "Promise", title: "Call", stars: 20, person: .mom)
        bubble.label = "2 days late"
        return bubble
    }()

    /// Your own words under "Catch up": no alien, since Nudge didn't say them.
    private static let yourWords: Bubble = {
        var bubble = catchUp("Priya", face: "priya", label: "Due today", says: "Bring back the blue bowl")
        bubble.nudgeSays = false
        return bubble
    }()
}

#Preview("Today's bubbles") { TodayBubbleStates().padding(40).background(NudgeColor.sky) }
#Preview("Today's bubbles, dark") {
    TodayBubbleStates().padding(40).background(NudgeColor.sky).preferredColorScheme(.dark)
}
#Preview("Late") { TodayBubbleStates(.late).padding(40).background(NudgeColor.sky) }
#Preview("At their longest") { TodayBubbleStates(.long).padding(40).background(NudgeColor.sky) }
#Preview("Long words") { TodayBubbleStates(.longWords).padding(40).background(NudgeColor.sky) }
#Preview("Optional, at its longest") { TodayBubbleStates(.longOptional).padding(40).background(NudgeColor.sky) }

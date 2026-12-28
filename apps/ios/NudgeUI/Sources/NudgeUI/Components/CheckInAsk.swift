import SwiftUI

/// One thing the morning check-in asks about (spec 008, "The morning check-in"; board "How did yesterday go?"): the
/// friend's face, what it was, why it's asked or what you said, and one row of answers. A second question takes the
/// first one's place in the same row, so the card never changes size.
public struct CheckInAsk: View {
    public struct Answer: Sendable {
        let title: String
        let systemImage: String?
        let stars: Int?
        let picked: Bool
        let pick: @MainActor @Sendable () -> Void

        /// - Parameter stars: what it earns, on what you did ("Called ★ 20").
        public init(
            _ title: String, systemImage: String? = nil, stars: Int? = nil, picked: Bool,
            pick: @escaping @MainActor @Sendable () -> Void
        ) {
            self.title = title
            self.systemImage = systemImage
            self.stars = stars
            self.picked = picked
            self.pick = pick
        }
    }

    public enum Answers: Sendable {
        /// Sharing the row's width: "Did it" and "Didn't", or the days. They scroll sideways when they don't fit.
        case even([Answer])
        /// Each as wide as its words, scrolling sideways past the card's edge: what you did, or what now.
        case scrolling([Answer])
    }

    let title: String
    let line: String
    let change: (() -> Void)?
    let name: String
    let photo: Image?
    let answers: Answers
    /// Snapshots can't draw a scroll view: they get the start of the row, cut at the card's edge.
    fileprivate var scrolls = true
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 40

    /// - Parameters:
    ///   - title: "Call Mom", "Catch up with Leo".
    ///   - line: why it's asked ("You promised", "Due yesterday"), then what you said ("Didn't do it").
    ///   - change: goes back to the first question; nil while it shows.
    ///   - name: the friend's first and last name, for the initials when there's no photo.
    public init(
        _ title: String, line: String, change: (() -> Void)? = nil, name: String, photo: Image?, answers: Answers
    ) {
        self.title = title
        self.line = line
        self.change = change
        self.name = name
        self.photo = photo
        self.answers = answers
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: NudgeSpace.m) {
                FriendFace(name: name, photo: photo, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 5) {
                        Text(line).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                        if let change { ChangeLink(title: title, action: change) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            row
                // Drawn 40 pt tall; each tap area is the full 44.
                .frame(height: max(height, 44)).padding(.vertical, -2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, NudgeSpace.m)
        .clipShape(RoundedRectangle(cornerRadius: NudgeRadius.card))
        .nudgeCard(radius: NudgeRadius.card)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var row: some View {
        switch answers {
        case .even(let answers):
            ViewThatFits(in: .horizontal) {
                pills(answers, even: true).padding(.horizontal, 14)
                scroll(answers)
            }
        case .scrolling(let answers): scroll(answers)
        }
    }

    @ViewBuilder private func scroll(_ answers: [Answer]) -> some View {
        if scrolls {
            ScrollView(.horizontal) { pills(answers, even: false) }
                .contentMargins(.horizontal, 14, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        } else {
            pills(answers, even: false).padding(.horizontal, 14)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pills(_ answers: [Answer], even: Bool) -> some View {
        HStack(spacing: 7) {
            ForEach(answers, id: \.title) { AnswerPill(answer: $0, even: even, height: height) }
        }
    }
}

/// "Change", after what you said: the first question comes back.
private struct ChangeLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button("Change", action: action)
            .font(NudgeFont.rowStatus.weight(.bold)).foregroundStyle(NudgeColor.maroon)
            .buttonStyle(.plain)
            .padding(.horizontal, NudgeSpace.s).padding(.vertical, 14).contentShape(Rectangle())
            .padding(.horizontal, -NudgeSpace.s).padding(.vertical, -14)
            .accessibilityLabel("Change your answer to \(title)")
    }
}

private struct AnswerPill: View {
    /// The most of the row one answer takes, so the next one still shows: a long name is cut in its middle.
    @ScaledMetric(relativeTo: .body) private var widest: CGFloat = 210

    let answer: CheckInAsk.Answer
    let even: Bool
    let height: CGFloat

    var body: some View {
        AtMost(width: even ? nil : widest) { button }
    }

    private var button: some View {
        Button(action: answer.pick) {
            HStack(spacing: 6) {
                if let image = answer.systemImage {
                    Image(systemName: image).font(NudgeFont.pill)
                        .foregroundStyle(answer.picked ? .white : NudgeColor.inkSoft)
                }
                Text(answer.title).font(NudgeFont.body(14.5, .bold, relativeTo: .body))
                    .foregroundStyle(answer.picked ? .white : NudgeColor.ink)
                    .lineLimit(1).truncationMode(.middle)
                    // Sharing a row, no word is cut: a wider one takes a little from the others.
                    .fixedSize(horizontal: even, vertical: false)
                if let stars = answer.stars {
                    HStack(spacing: 3) {
                        RainbowStar(size: 13, relativeTo: .footnote)
                        Text("\(stars)").font(NudgeFont.pill)
                            .foregroundStyle(answer.picked ? .white : NudgeColor.maroon)
                    }
                }
            }
            .padding(.horizontal, even ? NudgeSpace.xs : NudgeSpace.m)
            .frame(maxWidth: even ? .infinity : nil).frame(height: height)
            .background(answer.picked ? NudgeColor.maroonFill : NudgeColor.answer, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(answer.stars.map { "\(answer.title), \($0) stars" } ?? answer.title)
        .accessibilityAddTraits(answer.picked ? .isSelected : [])
    }
}

/// As wide as its words, up to `width`; as wide as it's given with none.
private struct AtMost: Layout {
    let width: CGFloat?

    private func size(_ proposal: ProposedViewSize, _ view: LayoutSubview) -> CGSize {
        guard let width else { return view.sizeThatFits(proposal) }
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first.map { size(proposal, $0) } ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The flame's line over "Open Today": what your answers do to it. Two lines of room always, so nothing under it moves;
/// on a tint while an answer would put the flame out.
public struct CheckInFlame: View {
    let words: String
    let days: Int
    let isOut: Bool
    let warns: Bool
    let room: [String]

    /// - Parameters:
    ///   - days: the flame's days now, for its colour.
    ///   - isOut: it went out while you were away.
    ///   - warns: an answer you picked puts it out.
    ///   - room: other words the line may change to; it keeps room for the longest.
    public init(_ words: String, days: Int, isOut: Bool = false, warns: Bool = false, room: [String] = []) {
        self.words = words
        self.days = days
        self.isOut = isOut
        self.warns = warns
        self.room = room
    }

    public var body: some View {
        HStack(spacing: 11) {
            StreakFlame(days: days, size: 28, grey: isOut)
            ZStack(alignment: .leading) {
                ForEach(["\n"] + room, id: \.self) { Text($0).hidden() }
                Text(words)
            }
            .font(NudgeFont.body(14.5, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(
            warns ? NudgeColor.maroon.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: NudgeRadius.row)
        )
        .accessibilityElement(children: .ignore).accessibilityLabel(words)
        // It changes away from the answer VoiceOver is on.
        .onChange(of: words) { AccessibilityNotification.Announcement(words).post() }
    }
}

/// The check-in as on the board: nothing answered, some answered with one let go, back after days away, and long names.
/// Taps change nothing here.
public struct CheckInAskStates: View {
    public enum Part: Sendable { case opens, answered, away, long, letGo }
    let part: Part
    let scrolls: Bool

    public init(_ part: Part, scrolls: Bool = true) {
        self.part = part
        self.scrolls = scrolls
    }

    public var body: some View {
        VStack(spacing: 10) {
            switch part {
            case .opens:
                CheckInTop("How did yesterday go?", line: "Answer all three and Today opens.")
                ask("Call Mom", "You promised", "mom", .even(Self.did(nil)))
                ask("Help Sam pack up the old apartment", "You promised", "sam", .even(Self.did(nil)))
                ask("Catch up with Leo", "Due yesterday", "leo", .even(Self.did(nil)))
                CheckInFlame("Your 22-day flame keeps going if you did all three.", days: 22)
                Self.buttons("I didn’t do any of these", ready: false)
            case .answered:
                CheckInTop("How did yesterday go?", line: "What you did counts for yesterday.")
                ask("Call Mom", "You promised", "mom", .even(Self.did("Did it")))
                ask(
                    "Help Sam pack up the old apartment", "Didn’t do it", change: true, "sam",
                    .scrolling(Self.answers(["Do it today", "Sam cancelled", "Let it go"], ["Let it go"])))
                ask("Catch up with Leo", "Did it", change: true, "leo", .scrolling(Self.kinds(.call)))
                CheckInFlame(
                    "This puts out your 22-day flame, and Sam shows Drifting.", days: 22, warns: true)
                Self.buttons("Clear my answers", ready: true)
            case .away:
                CheckInTop("What happened since Wednesday?", line: "What you did counts for that day.")
                ask(
                    "Call Mom", "Did it. Which day?", change: true, "mom",
                    .even(Self.answers(["Wed", "Thu", "Fri", "Sat"], ["Wed"])))
                ask(
                    "Text Priya", "You promised. Tap the days you did", "priya",
                    .even(Self.answers(["Thu", "Fri", "Sat", "None"], ["Thu", "Fri"])))
                ask("Catch up with Leo", "Was due Wed. Now 4 days late", "leo", .even(Self.did("Didn’t")))
                CheckInFlame("Your flame went out on Saturday, when Leo was 3 days late.", days: 0, isOut: true)
                Self.buttons("Clear my answers", ready: true)
            case .letGo:
                ask(
                    "Help Sam pack up the old apartment", "Didn’t do it", change: true, "sam",
                    .scrolling(Self.answers(["Do it today", "Sam cancelled", "Let it go"], ["Let it go"])))
                ask("Catch up with Leo", "Did it", change: true, "leo", .scrolling(Self.kinds(.call)))
                CheckInFlame(
                    "This puts out your 22-day flame, and Sam shows Drifting.", days: 22, warns: true)
            case .long:
                long(
                    .scrolling(
                        Self.answers(
                            ["Do it today", "Maximiliana-Alexandrina cancelled", "Let it go"], ["Do it today"])
                    ))
                long(
                    .even(Self.answers(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "None"], ["Mon"])),
                    line: "You promised. Tap the days you did")
                CheckInFlame(
                    "This puts out your 365-day flame, and Maximiliana-Alexandrina shows Drifting.",
                    days: 365, warns: true)
            }
        }
    }

    private func long(_ answers: CheckInAsk.Answers, line: String = "Didn’t do it") -> CheckInAsk {
        var ask = CheckInAsk(
            "Help Maximiliana-Alexandrina with the big move", line: line, change: line == "Didn’t do it" ? {} : nil,
            name: "Maximiliana-Alexandrina Montgomery", photo: nil, answers: answers)
        ask.scrolls = scrolls
        return ask
    }

    private func ask(
        _ title: String, _ line: String, change: Bool = false, _ face: String, _ answers: CheckInAsk.Answers
    ) -> CheckInAsk {
        var ask = CheckInAsk(
            title, line: line, change: change ? {} : nil, name: face, photo: SampleFace.named(face), answers: answers)
        ask.scrolls = scrolls
        return ask
    }

    private static func did(_ picked: String?) -> [CheckInAsk.Answer] {
        answers(["Did it", "Didn’t"], picked.map { [$0] } ?? [])
    }

    private static func answers(_ titles: [String], _ picked: [String]) -> [CheckInAsk.Answer] {
        titles.map { title in .init(title, picked: picked.contains(title)) {} }
    }

    private static func kinds(_ picked: CountsAs) -> [CheckInAsk.Answer] {
        let stars: [(CountsAs, Int)] = [(.text, 10), (.call, 20), (.meetUp, 40), (.play, 20)]
        return stars.map { kind, stars in
            .init(kind.did, systemImage: kind.systemImage, stars: stars, picked: kind == picked) {}
        }
    }

    private static func buttons(_ link: String, ready: Bool) -> some View {
        VStack(spacing: 0) {
            NudgeButton("Open Today") {}.disabled(!ready)
            NudgeButton(link, kind: .quiet) {}
        }
    }
}

#Preview("Check-in opens") { CheckInAskStates(.opens).padding().nudgeSoftPage() }
#Preview("Check-in opens, dark") { CheckInAskStates(.opens).padding().nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("Answered") { CheckInAskStates(.answered).padding().nudgeSoftPage() }
#Preview("Answered, dark") { CheckInAskStates(.answered).padding().nudgeSoftPage().preferredColorScheme(.dark) }
#Preview("After days away") { CheckInAskStates(.away).padding().nudgeSoftPage() }
#Preview("After days away, dark") {
    CheckInAskStates(.away).padding().nudgeSoftPage().preferredColorScheme(.dark)
}
#Preview("Long names") { CheckInAskStates(.long).padding().nudgeSoftPage() }
#Preview("Large text") {
    ScrollView { CheckInAskStates(.answered).padding() }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

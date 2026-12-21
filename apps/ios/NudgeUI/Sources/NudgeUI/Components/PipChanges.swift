import SwiftUI

/// What a settled day did to friends' pips (specs/008-stars-streak, "Finishing the check-in"; frames
/// `UpNext/check-in cleared · chip drops in`, `· pip down` and `· pips up and down`): a small white chip under the dark
/// one, with a row for each friend whose pips moved: face, name, arrow, the five pips and "4 of 5". The columns line up
/// across rows. Only the arrow and the count take a colour, green up and red down (Tim, 2026-12-20); the pips keep
/// their Friends colours, and a lost pip is an outline. Rows that went up come first.
public struct PipChanges: View {
    /// One friend's pips, before and after.
    public struct Change: Identifiable, Sendable {
        public let id: String
        /// The name shown, as saved (a label keeps the emoji).
        public let name: String
        /// For the initials when there's no photo.
        public let fullName: String
        public let photo: Image?
        public let from: Int
        public let to: Int

        public init(id: String, name: String, fullName: String? = nil, photo: Image? = nil, from: Int, to: Int) {
            self.id = id
            self.name = name
            self.fullName = fullName ?? name
            self.photo = photo
            self.from = from
            self.to = to
        }

        var up: Bool { to > from }
    }

    let changes: [Change]
    let plays: Bool
    /// While playing: the pips still show where they were, then change with a glow, then settle.
    @State private var step = Step.before
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step { case before, changing, still }

    /// - Parameter plays: the pips start where they were and change a moment after the chip shows (the pip filling
    ///   with a small glow, or emptying to an outline). Off, or with Reduce Motion, they show the end at once.
    public init(_ changes: [Change], plays: Bool = false) {
        self.changes = changes.filter(\.up) + changes.filter { !$0.up }
        self.plays = plays
    }

    public var body: some View {
        Grid(alignment: .leading, horizontalSpacing: NudgeSpace.s, verticalSpacing: 2) {
            ForEach(changes) { change in
                GridRow {
                    PersonPhoto(name: change.fullName, photo: change.photo, size: 22)
                    Text(change.name).font(NudgeFont.personChip).foregroundStyle(NudgeColor.ink).lineLimit(1)
                    Text(change.up ? "▲" : "▼").font(NudgeFont.body(9, .bold, relativeTo: .caption2))
                        .foregroundStyle(tint(change))
                    pips(change)
                    Text("\(change.to) of 5").font(NudgeFont.pillDetail).foregroundStyle(tint(change))
                        .monospacedDigit().gridColumnAlignment(.trailing)
                }
                .frame(minHeight: 22)
            }
        }
        .padding(.vertical, 4).padding(.leading, 5).padding(.trailing, 12)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(color: NudgeColor.pipChipShadow, radius: 4, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .task {
            guard plays, !reduceMotion else {
                step = .still
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.3)) { step = .changing }
            try? await Task.sleep(for: .milliseconds(800))
            withAnimation(.easeOut(duration: 0.5)) { step = .still }
        }
    }

    private func pips(_ change: Change) -> some View {
        let shown = plays && step == .before ? change.from : change.to
        return Pips(shown, was: change.from, glow: step == .changing)
    }

    private func tint(_ change: Change) -> Color { change.up ? NudgeColor.doneInk : NudgeColor.danger }

    /// "Priya, up to 4 of 5 pips. Noah, down to 2 of 5 pips."
    var spoken: String {
        changes.map { "\($0.name), \($0.up ? "up" : "down") to \($0.to) of 5 pips." }.joined(separator: " ")
    }
}

/// The chips after a check-in, for previews, the gallery and the snapshot test: the dark chip on a cleared and on a
/// missed day, the pip chip up, down and both, and the streak chip glowing as it goes up.
public struct FinishChipsStates: View {
    let sky: Bool

    /// - Parameter sky: on Today's sky, as on the phone; the snapshot leaves it out to keep its picture small.
    public init(sky: Bool = true) { self.sky = sky }

    private static let priya = PipChanges.Change(
        id: "p", name: "Priya", photo: Image("head-priya", bundle: .module), from: 3, to: 4)
    private static let noah = PipChanges.Change(
        id: "n", name: "Noah", photo: Image("head-noah", bundle: .module), from: 3, to: 2)
    private static let leo = PipChanges.Change(id: "l", name: "Leo Park", from: 5, to: 3)

    public var body: some View {
        VStack(spacing: NudgeSpace.m) {
            Toast("Monday cleared", streak: 42)
            Toast("Monday missed · clear today to keep your streak")
            PipChanges([Self.priya])
            PipChanges([Self.noah])
            // Given down first: up still comes first.
            PipChanges([Self.noah, Self.priya])
            // A net of two down: both lost pips are outlines.
            PipChanges([Self.leo])
            HStack(spacing: NudgeSpace.m) {
                Chip(text: "41", label: "41 day streak") { StreakFlame(days: 41) }
                Chip(text: "42", label: "42 day streak", glow: true) { StreakFlame(days: 42) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, NudgeSpace.l)
        .background { if sky { NudgeColor.sky } }
    }
}

#Preview("Finishing the check-in") {
    FinishChipsStates()
}

#Preview("Finishing the check-in, dark") {
    FinishChipsStates().preferredColorScheme(.dark)
}

#Preview("Pip chip playing") {
    PipChanges(
        [
            .init(id: "p", name: "Priya", photo: Image("head-priya", bundle: .module), from: 3, to: 4),
            .init(id: "n", name: "Noah", photo: Image("head-noah", bundle: .module), from: 3, to: 2),
        ], plays: true
    )
    .padding(40).background(NudgeColor.sky)
}

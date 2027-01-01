import NudgeUI
import SwiftUI

/// What moving a promise to a day costs, said on the Day page before it moves (Tim, 2026-12-16;
/// specs/013-edit-in-place, "Moving the day"): the Kept your word bonus ending, when it's after the first day, or the
/// day locking when it's today. A move with neither has no cost: earlier keeps the bonus (Tim, 2026-12-27), and moving
/// back brings it back.
struct MoveCost: Equatable {
    /// Which of the costs it is, for the line's icon.
    enum Kind: Equatable {
        case endsBonus
        case locks
    }

    let kind: Kind
    /// "Moving it to Sun ends the Kept your word bonus (+10 ★)."
    let line: String
    /// "Move to Sun".
    let button: String

    /// The promise as the Day page needs it.
    struct Promise: Equatable {
        /// The day the server has: a move still in edit in place's half second hasn't cost anything yet.
        let day: String
        /// The day it was first set for: a move past it ends the bonus.
        let firstDay: String
        /// Keeping it would still earn the bonus.
        let bonusOnOffer: Bool
        /// The bonus's stars, when there's one number to say (one person on it); nil leaves the number out.
        let bonusStars: Int?
    }

    /// Whether the bonus is on offer with the server's day `saved`: only by its first day, and only if a reading ever
    /// offered it. Moving back brings it back (Tim, 2026-12-16); a make-up, or one promised on its own day, never offered
    /// it.
    static func bonusOnOffer(saved: String, readings: [PromiseItem]) -> Bool {
        readings.contains { reading in reading.keptYourWord && reading.firstDay.map { saved <= $0 } ?? false }
    }

    /// nil when moving `promise` to `picked` costs nothing (or isn't a move).
    static func of(_ promise: Promise, picked: String, today: String) -> MoveCost? {
        guard picked != promise.day else { return nil }
        if picked == today {
            return MoveCost(
                kind: .locks,
                line: "On its day a promise is locked. You can't move it again: you keep it or say you can't make it.",
                button: "Move to today")
        }
        guard promise.bonusOnOffer, picked > promise.firstDay else { return nil }
        let to = words(picked, today: today)
        let bonus = promise.bonusStars.map { "the Kept your word bonus (+\($0) ★)" } ?? "the Kept your word bonus"
        return MoveCost(kind: .endsBonus, line: "Moving it to \(to) ends \(bonus).", button: "Move to \(to)")
    }

    /// "today", "tomorrow", "Sun" within the week, "Sun Dec 27" after.
    static func words(_ day: String, today: String) -> String {
        if day == today { return "today" }
        if day == LocalDay.adding(1, to: today) { return "tomorrow" }
        if day <= LocalDay.adding(6, to: today) { return LocalDay.words(day, .dateTime.weekday(.abbreviated)) }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .replacingOccurrences(of: ",", with: "")
    }
}

/// The cost as it shows above the Day page's button: an icon for what it is, then the line, in ink.
struct MoveCostLine: View {
    let cost: MoveCost
    /// As tall as the line's capitals, growing with the text size.
    @ScaledMetric(relativeTo: .body) private var starSize: CGFloat = 16

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            Image(systemName: icon).foregroundStyle(NudgeColor.inkSoft)
                // One column for every icon, so the words always start in the same place.
                .frame(width: 20).accessibilityHidden(true)
            words.font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(cost.line.replacingOccurrences(of: "★", with: "stars"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("move-cost")
    }

    /// The line, with the drawn star where its ★ is.
    private var words: Text {
        guard let mark = cost.line.range(of: "★") else { return Text(cost.line) }
        let before = String(cost.line[..<mark.lowerBound])
        let after = String(cost.line[mark.upperBound...])
        return Text("\(before)\(RainbowStar.words(size: starSize))\(after)")
    }

    private var icon: String {
        switch cost.kind {
        case .endsBonus: "star"
        case .locks: "lock"
        }
    }
}

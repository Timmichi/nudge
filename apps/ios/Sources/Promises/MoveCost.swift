import NudgeUI
import SwiftUI

/// What moving a promise to a day costs, said on the Day page before it moves (Tim, 2026-12-16;
/// specs/013-edit-in-place, "Moving the day"): the Kept your word bonus ending, the day locking when it's today, or the
/// bonus not coming back when it goes back to its first day. A move with none of these has no cost and saves at once.
struct MoveCost: Equatable {
    /// Which of the costs it is, for the line's icon.
    enum Kind: Equatable {
        case endsBonus
        case locks
        case noBonusBack
    }

    let kind: Kind
    /// "Moving it to Sun ends the Kept your word bonus (+40 ★)."
    let line: String
    /// "Move to Sun".
    let button: String

    /// The promise as the Day page needs it.
    struct Promise: Equatable {
        /// The day the sheet shows now (saved or waiting to be).
        let day: String
        /// Its day as first set; nil when the server didn't send it.
        let firstDay: String?
        /// Keeping it would still earn the bonus.
        let bonusOnOffer: Bool
        /// The bonus's stars, when there's one number to say (one person on it); nil leaves the number out.
        let bonusStars: Int?
        /// It was made by Pick a new day, so it never had a bonus to bring back.
        let makesUp: Bool
        /// "Saved · Undo" can still take the last move back to `firstDay` with the server's Undo, bonus included.
        let undoBringsBonusBack: Bool
    }

    /// nil when moving `promise` to `picked` costs nothing (or isn't a move).
    static func of(_ promise: Promise, picked: String, today: String) -> MoveCost? {
        guard picked != promise.day else { return nil }
        let bonus = promise.bonusStars.map { "the Kept your word bonus (+\($0) ★)" } ?? "the Kept your word bonus"
        let to = words(picked, today: today)
        if picked == today {
            return MoveCost(
                kind: .locks,
                line: promise.bonusOnOffer
                    ? "Moving it to today ends \(bonus) and locks its day: you can't move it again."
                    : "On its day a promise is locked. You can't move it again: you keep it or say you can't make it.",
                button: "Move to today")
        }
        if promise.bonusOnOffer {
            return MoveCost(kind: .endsBonus, line: "Moving it to \(to) ends \(bonus).", button: "Move to \(to)")
        }
        if picked == promise.firstDay, !promise.makesUp {
            let line = "Moving it back to \(to) won't bring back the Kept your word bonus."
            return MoveCost(
                kind: .noBonusBack,
                line: promise.undoBringsBonusBack ? line + " Tap Undo at the top to get it back." : line,
                button: "Move back to \(to)")
        }
        return nil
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            Image(systemName: icon).foregroundStyle(NudgeColor.inkSoft)
                // One column for every icon, so the words always start in the same place.
                .frame(width: 20).accessibilityHidden(true)
            Text(cost.line).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("move-cost")
    }

    private var icon: String {
        switch cost.kind {
        case .endsBonus: "star"
        case .locks: "lock"
        case .noBonusBack: "arrow.uturn.backward"
        }
    }
}

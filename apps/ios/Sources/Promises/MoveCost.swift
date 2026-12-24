import NudgeUI
import SwiftUI

/// What moving a promise to a day costs, said on the Day page before it moves (Tim, 2026-12-16;
/// specs/013-edit-in-place, "Moving the day"): the Kept your word bonus ending, or the day locking when it's today. A
/// move with neither has no cost and saves at once; moving back to its first day is one, as it brings the bonus back.
struct MoveCost: Equatable {
    /// Which of the costs it is, for the line's icon.
    enum Kind: Equatable {
        case endsBonus
        case locks
    }

    let kind: Kind
    /// "Moving it to Sun ends the Kept your word bonus (+40 ★)."
    let line: String
    /// "Move to Sun".
    let button: String

    /// The promise as the Day page needs it.
    struct Promise: Equatable {
        /// The day the server has: a move still in edit in place's half second hasn't cost anything yet.
        let day: String
        /// Keeping it would still earn the bonus.
        let bonusOnOffer: Bool
        /// The bonus's stars, when there's one number to say (one person on it); nil leaves the number out.
        let bonusStars: Int?

        /// "the Kept your word bonus (+40 ★)".
        var bonus: String {
            bonusStars.map { "the Kept your word bonus (+\($0) ★)" } ?? "the Kept your word bonus"
        }
    }

    /// Whether the bonus is on offer with the server's day `saved`: only on its first day, and only if a reading taken
    /// while it was on its first day offered it. Moving back to the first day brings it back (Tim, 2026-12-16); a
    /// make-up, or one promised on its own day, never offered it.
    static func bonusOnOffer(saved: String, readings: [PromiseItem]) -> Bool {
        readings.contains { $0.firstDay == saved && $0.day == saved && $0.keptYourWord }
    }

    /// nil when moving `promise` to `picked` costs nothing (or isn't a move).
    static func of(_ promise: Promise, picked: String, today: String) -> MoveCost? {
        guard picked != promise.day else { return nil }
        let bonus = promise.bonus
        let to = words(picked, today: today)
        if picked == today {
            return MoveCost(
                kind: .locks,
                line: promise.bonusOnOffer
                    ? "Moving it to today ends \(bonus) and locks its day: you can't move it again."
                    : "On its day a promise is locked. You can't move it again: you keep it or say you can't make it.",
                button: "Move to today")
        }
        guard promise.bonusOnOffer else { return nil }
        return MoveCost(kind: .endsBonus, line: "Moving it to \(to) ends \(bonus).", button: "Move to \(to)")
    }

    /// Doing it before its day ends the bonus, which is only for keeping it on its day (Tim, 2026-12-16): said above the
    /// sheet's buttons while it's on offer; nil on its day, or with no bonus to lose.
    static func earlyKeep(_ promise: Promise, today: String) -> String? {
        guard promise.day > today, promise.bonusOnOffer else { return nil }
        return "Doing it today ends \(promise.bonus)."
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
        }
    }
}

/// Above a promise's buttons before its day: doing it now ends the bonus. Quiet, as it asks nothing. "(+40 ★)" goes
/// once a second friend is on it, and with it the line's second row, so the line keeps the most height it has had:
/// the card would drop a row under your finger as you add friends.
struct EarlyKeepLine: View {
    let line: String
    /// Kept by the sheet, so it's the same after its Day page or friend list too.
    @Binding var tallest: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            Image(systemName: "star").accessibilityHidden(true)
            Text(line).font(NudgeFont.text).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(NudgeColor.inkSoft)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            tallest = max(tallest, $0)
        }
        .frame(maxWidth: .infinity, minHeight: tallest, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("early-keep")
    }
}

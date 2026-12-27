import NudgeUI
import SwiftUI

/// The line under the day picker when the day picked is past the last day that keeps a friend's rhythm
/// (specs/006-nudges "A bubble reads", copy approved 2026-12-13). Save still works; it only says what happens.
struct MoveWarning: Equatable {
    let title: String
    var detail: String?

    /// nil while `picked` still keeps every rhythm this promise alone keeps. With several friends, the first past it.
    static func of(_ friends: [PromiseItem.Friend], picked: String, today: String) -> MoveWarning? {
        guard
            let friend = friends.first(where: { $0.state == "open" && $0.rhythmDueOn.map { picked > $0 } == true }),
            let last = friend.rhythmDueOn
        else { return nil }
        let name = plainName(friend.shortName)
        let pickedDay = weekday(picked)
        if friend.rhythmOverdue {
            // The covering week moves with each day, so the promise hides the nudge from 7 days before its day.
            return MoveWarning(
                title: "\(pickedDay) is too late to catch up with \(name)",
                detail: "You're overdue with \(name), so pick \(date(last)) or earlier to get back on track. "
                    + "\(pickedDay) still works, but \(name)'s nudge stays on Today until "
                    + "\(date(LocalDay.adding(-7, to: picked))).")
        }
        let due = last == today ? "today" : "on \(weekday(last))"
        return MoveWarning(
            title: "\(pickedDay) is after \(name)'s due day",
            detail: "To keep your rhythm with \(name), pick \(date(last)) or earlier. "
                + "\(pickedDay) still works, but \(name) will show as due \(due).")
    }

    /// On a new promise for a later day, when someone on it is due now: it doesn't move the due day (specs/
    /// 008-stars-streak, "Bubbles and what leaving one does"). With several friends, the one due first.
    static func new(with friends: [FriendItem], today: String, pastMidnight: Bool) -> MoveWarning? {
        // By the due day too: a promise you let go of has them Drifting on the day they're due.
        let due = friends.filter { $0.standing.map { $0.dueOn == today || $0.daysLate > 0 } == true }
        guard let first = due.max(by: { $0.standing?.daysLate ?? 0 < $1.standing?.daysLate ?? 0 }) else { return nil }
        let name = plainName(first.name)
        let late = first.standing.map { $0.daysLate > 0 } == true
        return MoveWarning(
            title: late
                ? "\(name) stays late until then."
                : "\(name) is due \(pastMidnight ? "tonight" : "today") and would be late until then.")
    }

    /// "Saturday".
    private static func weekday(_ day: String) -> String { LocalDay.words(day, .dateTime.weekday(.wide)) }

    /// "Fri Dec 11".
    private static func date(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .replacingOccurrences(of: ",", with: "")
    }
}

/// The warning as it shows: a caution icon, the title, and what happens if you keep the day.
struct MoveWarningLine: View {
    let warning: MoveWarning

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(NudgeColor.inkSoft)
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(warning.title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                if let detail = warning.detail {
                    Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

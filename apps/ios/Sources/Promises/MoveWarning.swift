import NudgeUI
import SwiftUI

/// The line under the day picker when the day picked is past a friend's due day
/// (specs/006-nudges "A bubble reads", copy approved 2026-12-26). Save still works; it only says what happens.
struct MoveWarning: Equatable {
    let title: String
    var detail: String?

    /// nil while `picked` is no later than every due day this promise stands in for. With several friends, the
    /// one due first. `flame` is the days there are to lose, 0 once it's out.
    static func of(_ friends: [PromiseItem.Friend], picked: String, flame: Int) -> MoveWarning? {
        guard
            let (friend, last) = friends.filter({ $0.state == "open" })
                .compactMap({ friend in friend.rhythmDueOn.map { (friend, $0) } })
                .min(by: { $0.1 < $1.1 }), picked > last
        else { return nil }
        let name = plainName(friend.shortName)
        let due = "\(name) is due \(date(last))"
        var late = 1
        while LocalDay.adding(late, to: last) < picked { late += 1 }
        let detail =
            if flame == 0 {
                "\(due) and will be \(StreakRead.days(late)) late by then."
            } else if late <= Flame.pausedDays {
                "\(due) and will be \(StreakRead.days(late)) late by then. Your flame pauses until you catch up."
            } else {
                "\(due). Your flame goes out on \(date(LocalDay.adding(Flame.pausedDays + 1, to: last))) unless you "
                    + "catch up sooner."
            }
        return MoveWarning(title: "\(weekday(picked)) is after \(name)'s due day", detail: detail)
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

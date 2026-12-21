import NudgeUI
import SwiftUI

/// The line under the day picker when the day picked is past the last day that keeps a friend's rhythm
/// (specs/006-nudges "A bubble reads", copy approved 2026-12-13). Save still works; it only says what happens.
struct MoveWarning: Equatable {
    let title: String
    let detail: String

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
                Text(warning.detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

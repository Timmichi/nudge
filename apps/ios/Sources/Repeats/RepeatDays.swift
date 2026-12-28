import Foundation
import NudgeUI

/// Which days a repeat comes on, so one date's day picker can fade the days another of its dates is on
/// (specs/016-repeats, "Moving one date").
extension PromiseCalls.RepeatDates {
    /// The dates of one about to be made.
    init?(_ sent: Components.Schemas.RepeatInput) {
        guard let every = RepeatPick.Every(rawValue: sent.every.rawValue) else { return nil }
        let pick = RepeatPick(
            every: every, interval: sent.interval ?? 1, weekdays: sent.weekdays ?? [], monthDay: sent.monthDay,
            endsOn: sent.endsOn)
        self.init(time: nil, pick: pick, startsOn: sent.startsOn)
    }

    /// Worked out as the server does (`rules/repeats.ts`): every 2 weeks counts from the week of its first date, and
    /// the 31st is a shorter month's last day.
    func comesOn(_ day: String) -> Bool {
        guard day >= startsOn, pick.endsOn.map({ day <= $0 }) ?? true, fits(day) else { return false }
        guard pick.every == .week, pick.interval > 1,
            let first = (0..<7).map({ LocalDay.adding($0, to: startsOn) }).first(where: fits),
            let from = LocalDay.utcDate(monday(of: first)), let to = LocalDay.utcDate(monday(of: day))
        else { return true }
        return Int((to.timeIntervalSince(from) / 604_800).rounded()) % pick.interval == 0
    }

    /// Whether it comes again after `day`: always, unless it ends.
    func comes(after day: String) -> Bool {
        guard let end = pick.endsOn else { return true }
        // Two months: the longest it waits between dates is one.
        return (1...62).map { LocalDay.adding($0, to: day) }.contains { $0 <= end && comesOn($0) }
    }

    private func fits(_ day: String) -> Bool {
        switch pick.every {
        case .day: return true
        case .week: return pick.weekdays.contains(LocalDay.weekday(day))
        case .month:
            let (date, wanted) = (LocalDay.dayOfMonth(day), pick.monthDay ?? 0)
            return date == wanted || (date < wanted && LocalDay.dayOfMonth(LocalDay.adding(1, to: day)) == 1)
        }
    }

    private func monday(of day: String) -> String { LocalDay.adding(-((LocalDay.weekday(day) + 6) % 7), to: day) }
}

extension TodayStore {
    /// The days another date of what `reminder` repeats on is on, for its day pickers; nil when it doesn't repeat. None
    /// once it has been moved by itself: any of them could be the day it came from, which it can go back to. The server
    /// refuses the others, in words.
    func daysTaken(for reminder: ReminderItem?) -> ((String) -> Bool)? {
        guard let reminder, let id = reminder.regularId else { return nil }
        guard let own = reminder.day, let dates = repeats[id], dates.comesOn(own) else { return { _ in false } }
        return { $0 != own && dates.comesOn($0) }
    }

    /// Reads what repeats, before a day picker needs it. Nothing read keeps what's known.
    func readRepeats() async {
        let read = await PromiseCalls.comingUp(api)
        if !Task.isCancelled, !read.repeats.isEmpty { repeats = read.repeats }
    }
}

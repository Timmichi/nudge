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

extension RepeatPick {
    /// How it reads on a card, as the server says it (`rules/repeats.ts`): "Every day", "Weekdays", "Every Tue",
    /// "Mon, Wed, Fri", "Every 2 weeks on Tue", "Every month on the 22nd".
    var words: String {
        if every == .day { return "Every day" }
        if every == .month {
            let date = monthDay ?? 1
            let ending = (11...13).contains(date) ? "th" : [1: "st", 2: "nd", 3: "rd"][date % 10] ?? "th"
            return "Every month on the \(date)\(ending)"
        }
        // Monday first, Sunday last.
        let days = [1, 2, 3, 4, 5, 6, 0].filter(weekdays.contains)
        let names = days.map { ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][$0] }.joined(separator: ", ")
        if interval == 2 { return "Every 2 weeks on \(names)" }
        if days.count == 7 { return "Every day" }
        if days == [1, 2, 3, 4, 5] { return "Weekdays" }
        return days.count == 1 ? "Every \(names)" : names
    }

    /// The first day it comes on, from `day` on: within the week, or the month for a date.
    func first(from day: String) -> String {
        var pick = self
        pick.endsOn = nil
        let dates = PromiseCalls.RepeatDates(time: nil, pick: pick, startsOn: day)
        return (0...31).map { LocalDay.adding($0, to: day) }.first(where: dates.comesOn) ?? day
    }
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

import Foundation
import NudgeUI

/// How a reminder's days and pings read on its card (frame `Sheet/new-reminder · for a friend`).
enum ReminderWords {
    /// A ping on the card: "Today · 6 PM", "Tomorrow · 9 AM", "Thu · 9 AM" in the week ahead, then "Sat, Mar 21 · 9 AM".
    /// `today` is the server's day.
    static func ping(_ ping: ReminderItem.Ping, today: String) -> String {
        "\(day(ping, today: today)) · \(PromiseItem.clock(ping.time))"
    }

    /// Whether a ping's day is called "tomorrow". One before 3 AM is said by its weekday (spec 012, item 4): `today` ends
    /// at 3 AM, so at 1 AM on Friday it's still Thursday, and a ping at 2 AM is an hour away.
    static func isTomorrow(_ ping: ReminderItem.Ping, today: String) -> Bool {
        ping.day == LocalDay.adding(1, to: today) && NudgeDay.of(ping: ping) == ping.day
    }

    /// A day on the card: "Sat, Mar 28".
    static func happens(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private static func day(_ ping: ReminderItem.Ping, today: String) -> String {
        let day = ping.day
        if day == today { return "Today" }
        if isTomorrow(ping, today: today) { return "Tomorrow" }
        if day > today, day <= LocalDay.adding(6, to: today) {
            return LocalDay.words(day, .dateTime.weekday(.abbreviated))
        }
        return happens(day)
    }

    /// A Coming up row's right side (spec 012, decision 5): its next ping still to come, "6 PM" on the row's own day,
    /// else with its day, "Fri 9 AM" within a week of it or "Feb 20 9 AM"; nil when none is left.
    static func nextPing(_ reminder: ReminderItem) -> String? { nextPing(reminder.pings, on: reminder.day) }

    /// The same for a row on `day` with these pings.
    static func nextPing(_ pings: [ReminderItem.Ping], on day: String?) -> String? {
        guard let next = pings.first(where: { !$0.sent }) else { return nil }
        let time = PromiseItem.clock(next.time)
        guard let day, next.day != day else { return time }
        let near = next.day >= LocalDay.adding(-6, to: day) && next.day <= LocalDay.adding(6, to: day)
        return LocalDay.words(next.day, near ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
            + " " + time
    }

    /// A tray row's quiet line, before who it's for (spec 012, item 4, Tim 2026-12-23): when it's due, then its next
    /// ping still to come, "Pings 6 PM", or else its last, "Pinged 9 AM", with "Sat" before the time on another day than
    /// today; no ping, nil. Ticked, only when it was due; No day yet names no ping, not even one that rang. One that
    /// repeats doesn't say "Due today" beside today's ping (specs/016-repeats, picture 5): that says it.
    static func rowLine(_ reminder: ReminderItem, today: String, now: Date = .now) -> (due: String?, ping: String?) {
        let due = due(reminder, today: today)
        let next = reminder.pingToCome(now: now)
        guard !reminder.done, reminder.day != nil, let ping = next ?? reminder.pings.last else { return (due, nil) }
        let words = "\(next == nil ? "Pinged" : "Pings") \(time(ping, today: today))"
        let saysToday = reminder.repeats != nil && reminder.day == today && NudgeDay.of(ping: ping) == today
        return (saysToday ? nil : due, words)
    }

    /// Under "Done" for one that repeats (specs/016-repeats, rule 3): "Next one tomorrow at 9 AM", "Next one Tuesday at
    /// 9 AM" up to a week ahead, then "Next one Tue, Jan 5 at 9 AM"; no time without a ping on its day. A ping before 3 AM
    /// is on the next day by the clock, and said by that day. nil when it has ended. `done` is the server's answer to Done.
    static func nextOne(_ done: ReminderItem, today: String) -> String? {
        guard let next = done.next else { return nil }
        guard let ping = done.pings.first(where: { NudgeDay.of(ping: $0) == done.day }) else {
            return "Next one \(nextDay(next, today: today, isTomorrow: next == LocalDay.adding(1, to: today)))"
        }
        let day = ping.day == done.day ? next : LocalDay.adding(1, to: next)
        let isTomorrow = isTomorrow(.init(day: day, time: ping.time), today: today)
        return "Next one \(nextDay(day, today: today, isTomorrow: isTomorrow)) at \(PromiseItem.clock(ping.time))"
    }

    private static func nextDay(_ day: String, today: String, isTomorrow: Bool) -> String {
        if isTomorrow { return "tomorrow" }
        let near = day > today && day <= LocalDay.adding(7, to: today)
        return near ? LocalDay.words(day, .dateTime.weekday(.wide)) : happens(day)
    }

    /// "6 PM" for a ping today, "Wed 6 PM" on another day.
    static func time(_ ping: ReminderItem.Ping, today: String) -> String {
        (ping.day == today ? "" : "\(dayWord(ping.day, today: today)) ") + PromiseItem.clock(ping.time)
    }

    /// "Due today", "Due Sun", "Due Dec 28", or "No day yet"; "Was due Mon" for one not ticked whose day has gone by.
    private static func due(_ reminder: ReminderItem, today: String) -> String {
        guard let day = reminder.day else { return "No day yet" }
        return "\(dueWord(day, today: today, done: reminder.done)) \(dayWord(day, today: today))"
    }

    /// "Due", or "Was due" for one not ticked whose day has gone by: the tray's row and the card both start with it.
    static func dueWord(_ day: String, today: String, done: Bool) -> String {
        day < today && !done ? "Was due" : "Due"
    }

    /// "today", "Sun" within a week of it, else "Dec 28".
    static func dayWord(_ day: String, today: String) -> String {
        if day == today { return "today" }
        let near = day >= LocalDay.adding(-6, to: today) && day <= LocalDay.adding(6, to: today)
        return LocalDay.words(day, near ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
    }

    /// The moment a ping rings on this phone's clock, to tell whether it has passed; nil for one that can't be read.
    static func moment(_ ping: ReminderItem.Ping, in zone: TimeZone = .current) -> Date? {
        let day = ping.day.split(separator: "-").compactMap { Int($0) }
        let time = ping.time.split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, time.count == 2 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(
            from: DateComponents(year: day[0], month: day[1], day: day[2], hour: time[0], minute: time[1]))
    }
}

extension ReminderItem {
    /// Its next ping still to come, not yet sent: ticking it asks "It still pings you Fri at 9 AM" (spec 4).
    func pingToCome(now: Date = .now) -> Ping? {
        pings.first { !$0.sent && (ReminderWords.moment($0).map { $0 > now } ?? false) }
    }
}

extension ReminderNewDay {
    /// The day New day moves a reminder to, from `today` (the server's day; spec "Smaller rules"): Tomorrow; This
    /// weekend, the coming Saturday (on a Saturday or Sunday, the next one); Next week, next Monday; nil for No day yet.
    func day(from today: String) -> String? {
        let weekday = Self.weekday(today)
        switch self {
        case .tomorrow: return LocalDay.adding(1, to: today)
        case .thisWeekend: return LocalDay.adding(weekday == 7 ? 7 : 7 - weekday % 7, to: today)
        case .nextWeek: return LocalDay.adding(weekday == 2 ? 7 : (9 - weekday) % 7, to: today)
        case .noDayYet: return nil
        }
    }

    /// 1 Sunday … 7 Saturday, for a "YYYY-MM-DD".
    private static func weekday(_ day: String) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
            let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return 1 }
        return calendar.component(.weekday, from: date)
    }
}

extension NudgeDay {
    /// The Nudge day a ping comes on: before 3 AM on the clock it's the day before (the day ends at 3 AM). For grouping;
    /// words name `ping.day`.
    static func of(ping: ReminderItem.Ping) -> String {
        let hour = Int(ping.time.prefix(2)) ?? 12
        return hour < 3 ? LocalDay.adding(-1, to: ping.day) : ping.day
    }
}

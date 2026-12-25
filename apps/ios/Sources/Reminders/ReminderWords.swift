import Foundation
import NudgeUI

/// How a reminder's days and pings read on its card (frame `Sheet/new-reminder · for a friend`).
enum ReminderWords {
    /// A ping on the card: "Today · 6 PM", "Tomorrow · 9 AM", "Thu · 9 AM" in the week ahead, then "Sat, Mar 21 · 9 AM".
    /// `today` is the server's day.
    static func ping(_ ping: ReminderItem.Ping, today: String) -> String {
        "\(day(ping.day, today: today)) · \(PromiseItem.clock(ping.time))"
    }

    /// A day on the card: "Sat, Mar 28".
    static func happens(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private static func day(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day == LocalDay.adding(1, to: today) { return "Tomorrow" }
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

    /// A tray row's right side (spec 4): its day when that isn't today ("Sun", or "Dec 28" past the week ahead);
    /// today, the time of its next ping still to come today, or of its last one today ("6 PM"), or "Today" with none
    /// today (WHEN IT HAPPENS is today, its pings were earlier).
    static func when(_ reminder: ReminderItem, today: String, now: Date = .now) -> String {
        // In the tray every day with no day yet (Tim, 2026-12-22).
        guard let day = reminder.day else { return "No day" }
        if day != today {
            let near = day >= LocalDay.adding(-6, to: today) && day <= LocalDay.adding(6, to: today)
            return LocalDay.words(day, near ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
        }
        let todays = reminder.pings.filter { NudgeDay.of(ping: $0) == today }
        let next = todays.first { moment($0).map { $0 > now } ?? false } ?? todays.last
        return next.map { PromiseItem.clock($0.time) } ?? "Today"
    }

    /// When, on a tray row's quiet line before who it's for (design A, frame A6, Tim 2026-12-22), with a bell when it
    /// has a ping: its next ping still to come, "Pings 6 PM", or else its last, "Pinged 9 AM"; "Sat" before the time
    /// for a ping on another day, and " · for Sun" when the reminder's day isn't today. With no ping, just its day
    /// ("Today", "Sun", "No day"), no bell. Ticked, a ping still to come won't ring, so it isn't named (from
    /// /code-review).
    static func rowLine(_ reminder: ReminderItem, today: String, now: Date = .now) -> (time: String, bell: Bool) {
        let next = reminder.done ? nil : reminder.pingToCome(now: now)
        let gone = reminder.done ? reminder.pings.last(where: \.sent) : reminder.pings.last
        guard let ping = next ?? gone else {
            return (reminder.day.map { $0 == today ? "Today" : shortDay($0, today: today) } ?? "No day", false)
        }
        let pingDay = NudgeDay.of(ping: ping)
        let clock = PromiseItem.clock(ping.time)
        let at = pingDay == today ? clock : "\(shortDay(pingDay, today: today)) \(clock)"
        let forDay = reminder.day.flatMap { $0 == today ? nil : " · for \(shortDay($0, today: today))" } ?? ""
        return ("\(next == nil ? "Pinged" : "Pings") \(at)\(forDay)", true)
    }

    /// "Sun" within a week of today, else "Dec 28".
    private static func shortDay(_ day: String, today: String) -> String {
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
    /// The Nudge day a ping comes on: before 3 AM on the clock it's the day before (the day ends at 3 AM).
    static func of(ping: ReminderItem.Ping) -> String {
        let hour = Int(ping.time.prefix(2)) ?? 12
        return hour < 3 ? LocalDay.adding(-1, to: ping.day) : ping.day
    }
}

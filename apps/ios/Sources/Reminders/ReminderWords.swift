import Foundation
import NudgeUI

/// How a reminder's days and pings read on its card (frame `Sheet/new-reminder · for a friend`).
enum ReminderWords {
    /// A ping on the card: "Today · 6 PM", "Tomorrow · 9 AM", "Thu · 9 AM" in the week ahead, then "Sat, Mar 21 · 9 AM".
    /// `today` is the server's day.
    static func ping(_ ping: ReminderItem.Ping, today: String) -> String {
        "\(day(ping.day, today: today)) · \(PromiseItem.clock(ping.time))"
    }

    /// WHEN IT HAPPENS on the card: "Sat, Mar 28".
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

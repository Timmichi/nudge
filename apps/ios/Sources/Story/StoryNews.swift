import Foundation
import NudgeUI

/// Small questions to get you thinking about what to text (specs/019-first-setup, screen 5). They're fixed, never AI, and
/// fit an ordinary week, as most of the time nothing big is going on.
enum StoryQuestion {
    static func all(for name: String, hasNews: Bool) -> [String] {
        (hasNews ? ["What do you want to ask \(name) about what's coming up?"] : []) + [
            "What made you think of \(name)?",
            "What did you and \(name) last laugh about?",
            "What have you been meaning to ask \(name)?",
            "Have you seen anything \(name) would like?",
            "What's a small thing from your week you'd tell \(name)?",
            "What do you miss doing with \(name)?",
            "Nothing in mind? You can ask how \(name)'s week is going.",
        ]
    }
}

/// The setup's days and times, by the phone's clock: there's no account yet to ask the server.
enum StoryTime {
    static func today(_ now: Date = .now, in zone: TimeZone = .current) -> String {
        Date.ISO8601FormatStyle(timeZone: zone).year().month().day().format(now)
    }

    /// "today", "tomorrow", then "Thursday". The setup never goes past a week ahead.
    static func word(for day: String, today: String) -> String {
        if day == today { return "today" }
        if day == LocalDay.adding(1, to: today) { return "tomorrow" }
        return LocalDay.words(day, .dateTime.weekday(.wide))
    }

    static func hour(_ now: Date = .now, in zone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.component(.hour, from: now)
    }

    /// From 10 PM to 8 AM the setup offers the morning before it offers to text.
    static func isNight(hour: Int) -> Bool { hour >= 22 || hour < 8 }
}

/// When Nudge reminds you to text your friend: a day and an hour, as the reminder's ping has it.
struct StoryReminder: Equatable {
    let day: String
    let hour: Int

    /// The next morning at 10, which after midnight is today's.
    static func morning(today: String, hour: Int) -> StoryReminder {
        .init(day: hour < 8 ? today : LocalDay.adding(1, to: today), hour: 10)
    }

    /// Today at 7 PM, from 8 AM to 6 PM; nil when it's too late or too early to offer.
    static func evening(today: String, hour: Int) -> StoryReminder? {
        (8..<18).contains(hour) ? .init(day: today, hour: 19) : nil
    }

    /// "this evening", "this morning at 10", "tomorrow at 10", "Thursday at 1 PM".
    func words(today: String) -> String {
        if day == today { return hour == 10 ? "this morning at 10" : "this evening" }
        return "\(StoryTime.word(for: day, today: today)) at \(hour == 10 ? "10" : Self.clock(hour))"
    }

    /// "10 AM", "1 PM".
    static func clock(_ hour: Int) -> String { hour < 12 ? "\(hour) AM" : "\(hour == 12 ? 12 : hour - 12) PM" }
}

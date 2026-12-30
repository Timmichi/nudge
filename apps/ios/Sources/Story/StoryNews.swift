import Foundation
import NudgeUI

/// What your friend has coming up (specs/019-first-setup, screen 5), and the texts made from it (screen 6).
enum StoryNews: Hashable {
    case trip, interview, exam, job, move, other, unsure

    /// "Work or school", which asks which of these it is.
    static let work: [StoryNews] = [.interview, .exam, .job]

    var title: String {
        switch self {
        case .trip: "A trip"
        case .interview: "An interview"
        case .exam: "An exam"
        case .job: "A new job"
        case .move: "A move"
        case .other: "Something else"
        case .unsure: "I'm not sure"
        }
    }

    /// Three texts to pick from, never from AI. `when` is "today", "tomorrow", "Thursday", or nil without a day; `typed`
    /// is what you wrote for "Something else".
    func texts(to name: String, when: String?, typed: String = "") -> [String] {
        switch self {
        case .trip:
            [
                "Your trip's \(when ?? "coming up")! What are you most excited for?",
                "Have the best trip, \(name)! Send me a photo when you get there.",
                "All packed yet? I want to hear everything when you're back.",
            ]
        case .interview: Self.luck("the interview", name: name, when: when)
        case .exam: Self.luck("the exam", name: name, when: when)
        case .job:
            [
                when.map { "Good luck \($0)! Ready for the first day?" }
                    ?? "Good luck with the new job! When do you start?",
                "Hey \(name), how are you feeling about the new job?",
                "Rooting for you, \(name). Tell me how the first day goes!",
            ]
        case .move:
            [
                "You're moving \(when ?? "soon")! Need a hand with boxes?",
                "Hey \(name), how's the packing going?",
                "I can't wait to see the new place, \(name)!",
            ]
        case .other:
            [
                typed.isEmpty
                    ? Self.bigDay(name, when: when) : "Hey \(name), how are you feeling about \(typed)?",
                "I'm around this week if you need anything, \(name).",
                "Hey \(name), you've been on my mind. How are things?",
            ]
        case .unsure:
            [
                "Hey \(name)! What have you got coming up?",
                "Hey \(name), you've been on my mind. How have you been?",
                "Hey \(name)! What's new with you?",
            ]
        }
    }

    private static func luck(_ thing: String, name: String, when: String?) -> [String] {
        [
            when.map { "Good luck \($0)! What time's \(thing)?" } ?? "Good luck with \(thing)! When is it?",
            "Hey \(name), how are you feeling about \(thing)?",
            "Rooting for you, \(name). Tell me how \(thing) goes!",
        ]
    }

    private static func bigDay(_ name: String, when: String?) -> String {
        switch when {
        case nil: "Hey \(name), how are you feeling about everything coming up?"
        case "today": "Hey \(name), thinking of you today. How's it going?"
        case "tomorrow": "Hey \(name), big day tomorrow! How are you feeling?"
        case let day?: "Hey \(name), big day on \(day)! How are you feeling?"
        }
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

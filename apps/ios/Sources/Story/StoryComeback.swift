import Foundation
import NudgeUI

/// When Nudge is back and what for (specs/019-first-setup, screen 9): one ordinary reminder, always within a week.
struct StoryComeback: Equatable {
    enum About { case friend, missed, nobody }

    let reminder: StoryReminder
    /// "Friday", or "tomorrow at 10" when you picked the time.
    let when: String
    /// "to hear about Leo's interview".
    let why: String
    /// The reminder's own words.
    let what: String
    var details = ""
    var about = About.friend

    /// "Tell me on Friday", "Tell me tomorrow at 10".
    var tellMe: String {
        let needsOn = !["to", "this"].contains { when.hasPrefix($0) }
        return "Tell me \(needsOn ? "on " : "")\(when)"
    }
}

extension StoryFlow {
    /// The first that fits, in the spec's order.
    var comeback: StoryComeback {
        if let reminder {
            return .init(
                reminder: reminder, when: reminder.words(today: today), why: "to help you text \(name)",
                what: "Text \(name)", details: self.text(on: reminder.day))
        }
        func back(on day: String, _ why: String, _ what: String, _ about: StoryComeback.About = .friend)
            -> StoryComeback
        {
            .init(
                reminder: .init(day: day, hour: 10), when: StoryTime.word(for: day, today: today), why: why, what: what,
                about: about)
        }
        if let news, let newsDay {
            if news == .trip, newsDay >= LocalDay.adding(2, to: today) {
                return back(
                    on: LocalDay.adding(-1, to: newsDay), "before \(name)'s trip", "Wish \(name) a good trip")
            }
            return back(
                on: LocalDay.adding(1, to: newsDay), "to hear about \(name)'s \(news.onItsDay)",
                "Ask \(name) how it went")
        }
        let later = LocalDay.adding(5, to: today)
        if let news, news != .unsure {
            guard let thing = news.thing else {
                let typed = typedNews.trimmingCharacters(in: .whitespacesAndNewlines)
                return back(
                    on: later, "to ask how \(name)'s doing",
                    typed.isEmpty ? "Ask \(name) how it's going" : "Ask \(name) about \(typed)")
            }
            return back(on: later, "to ask about \(name)'s \(thing)", "Ask \(name) about the \(thing)")
        }
        if let missed {
            let name = plainName(missed.firstName)
            return back(on: later, "about \(name)", "Say hi to \(name)", .missed)
        }
        return back(on: later, "to help you add a second friend", "Add a second friend", .nobody)
    }
}

extension StoryNews {
    /// What to call it, as in "the new job"; nil for what you typed.
    fileprivate var thing: String? {
        switch self {
        case .trip: "trip"
        case .interview: "interview"
        case .exam: "exam"
        case .job: "new job"
        case .move: "move"
        case .other, .unsure: nil
        }
    }

    /// The same, once it has a day: a new job's is its first.
    fileprivate var onItsDay: String { self == .job ? "first day" : thing ?? "big day" }
}

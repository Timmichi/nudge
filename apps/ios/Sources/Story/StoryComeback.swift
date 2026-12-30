import Foundation
import NudgeUI

/// When Nudge is back and what for (specs/019-first-setup, screen 9): one ordinary reminder, always within a week.
struct StoryComeback: Equatable {
    enum About { case friend, missed, nobody }

    let reminder: StoryReminder
    /// "Friday", or "tomorrow at 10" when you picked the time.
    let when: String
    /// "to hear how it went for Leo".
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
                what: "Text \(name)", details: news.isEmpty ? question : note)
        }
        func back(
            on day: String, _ why: String, _ what: String, details: String = "", _ about: StoryComeback.About = .friend
        ) -> StoryComeback {
            .init(
                reminder: .init(day: day, hour: 10), when: StoryTime.word(for: day, today: today), why: why, what: what,
                details: details, about: about)
        }
        if let newsDay {
            return back(
                on: LocalDay.adding(1, to: newsDay), "to hear how it went for \(name)", "Ask \(name) how it went",
                details: news)
        }
        let later = LocalDay.adding(5, to: today)
        if !news.isEmpty {
            return back(on: later, "to ask how \(name)'s doing", "Ask \(name) how it's going", details: news)
        }
        if let missed {
            let name = plainName(missed.firstName)
            return back(on: later, "about \(name)", "Say hi to \(name)", .missed)
        }
        return back(on: later, "to help you add a second friend", "Add a second friend", .nobody)
    }
}

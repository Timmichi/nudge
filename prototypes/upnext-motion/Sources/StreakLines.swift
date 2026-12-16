import Foundation

// MARK: One short line each time the streak goes up (Tim, 2026-12-16): something to hold onto.
// Either about what you did yesterday with a friend (by what it counted as), or a general line about friendship.
// Written to docs/copy.md: plain, no em dashes, no slogans.
// Lines without an author are written for Nudge. Quotes with an author are public domain (old proverbs, and writers
// who died long ago); no lyrics or lines from modern games, films or books. Every quote is real and checkable: the
// author says where it comes from. Never make one up.
//
// Round 3 (Tim, 2026-12-16): mix the general lines with specific ones about friends and what you did, with small
// stats a person would hold on to, and give each milestone a bigger quote. The stats here are samples from the
// prototype's friends; the app works them out from what you did.

struct StreakLine: Equatable {
    let text: String
    var author: String? = nil
}

/// Which lines show when the streak goes up: a mix (stats about friends, what you did, general lines and the
/// odd quote), only lines about what you did, or only general lines.
enum LineMode: Int, CaseIterable {
    case mix, about, general
}

enum StreakLines {
    /// About what you did yesterday, by what it counted as.
    static func about(_ kind: CatchUpKind) -> [StreakLine] {
        switch kind {
        case .text: [
            StreakLine(text: "Somebody opened their phone to a message from you."),
            StreakLine(text: "A short text can make a friend's whole day."),
            StreakLine(text: "Texts back and forth keep a friend close between visits."),
        ]
        case .call: [
            StreakLine(text: "A friend heard your voice yesterday."),
            StreakLine(text: "The real news comes out on a call."),
            StreakLine(text: "Miles apart, and you still talked."),
        ]
        case .meetUp: [
            StreakLine(text: "Sharing a meal is one of the oldest ways to spend time with a friend."),
            StreakLine(text: "Time together in person is the time friends remember."),
            StreakLine(text: "Old friends and old wine are best.", author: "English proverb"),
        ]
        case .give: [
            StreakLine(text: "A friend has something from you that says you thought of them."),
            StreakLine(text: "It is more blessed to give than to receive.", author: "Acts 20:35"),
            StreakLine(text: "Small gifts carry a lot of thought."),
        ]
        case .help: [
            StreakLine(text: "A friend in need is a friend indeed.", author: "English proverb"),
            StreakLine(text: "Many hands make light work.", author: "English proverb"),
            StreakLine(text: "You helped when it counted. Friends remember that."),
        ]
        case .play: [
            StreakLine(text: "You laughed with a friend yesterday."),
            StreakLine(text: "Games go better with a friend across the table."),
            StreakLine(text: "Playing together keeps a friendship easy."),
        ]
        case .think: [
            StreakLine(text: "A friend knows you thought of them yesterday."),
            StreakLine(text: "Keeping up with a friend starts with remembering them."),
            StreakLine(text: "You kept a friend in mind, and it showed."),
        ]
        }
    }

    /// Specific lines: the friend, what you did and how often. The first is about yesterday's kind of catch-up.
    static func stats(_ kind: CatchUpKind) -> [StreakLine] {
        let yesterday: StreakLine = switch kind {
        case .text: StreakLine(text: "Leo has heard from you 3 times this week.")
        case .call: StreakLine(text: "Your 4th call with Rachel this month.")
        case .meetUp: StreakLine(text: "3rd time you've shown up for Noah this month.")
        case .give: StreakLine(text: "Mom & Dad have had 2 things from you since November.")
        case .help: StreakLine(text: "2nd time this month you've helped Mathias.")
        case .play: StreakLine(text: "Basketball with Mathias, 5 weeks running.")
        case .think: StreakLine(text: "You've kept Noah in mind on 6 days this month.")
        }
        return [
            yesterday,
            StreakLine(text: "5 friends heard from you this week."),
            StreakLine(text: "Mom & Dad have heard from you every week since October."),
            StreakLine(text: "You've called Rachel 9 days in a row."),
        ]
    }

    /// General lines about friendship.
    static let general: [StreakLine] = [
        StreakLine(text: "The only way to have a friend is to be one.", author: "Ralph Waldo Emerson"),
        StreakLine(text: "One more day of keeping up with your friends."),
        StreakLine(text: "A friend is, as it were, a second self.", author: "Cicero"),
        StreakLine(text: "Somebody heard from you yesterday."),
        StreakLine(text: "A true friend is the best possession.", author: "Benjamin Franklin"),
        StreakLine(text: "Little and often is how friendships grow."),
        StreakLine(text: "Friendship is a single soul dwelling in two bodies.", author: "Aristotle"),
        StreakLine(text: "Your friends notice when you keep showing up."),
        StreakLine(text: "Hold a true friend with both your hands.", author: "Nigerian proverb"),
        StreakLine(text: "Another day you made time for someone."),
        StreakLine(text: "There is a friend that sticketh closer than a brother.", author: "Proverbs 18:24"),
    ]

    /// A bigger quote for each milestone.
    static func milestone(_ day: Int) -> StreakLine? {
        guard Milestone.isMilestone(day) else { return nil }
        return milestones[day] ?? later[(day / 100) % later.count]
    }

    private static let milestones: [Int: StreakLine] = [
        3: StreakLine(text: "Little by little, one travels far.", author: "Spanish proverb"),
        7: StreakLine(text: "True friendship is a plant of slow growth.", author: "George Washington, in a letter, 1783"),
        14: StreakLine(text: "Iron sharpeneth iron; so a man sharpeneth the countenance of his friend.", author: "Proverbs 27:17"),
        30: StreakLine(text: "We are what we repeatedly do. Excellence, then, is not an act but a habit.",
                       author: "Will Durant, The Story of Philosophy"),
        50: StreakLine(text: "A man, Sir, should keep his friendship in constant repair.",
                       author: "Samuel Johnson, in Boswell's Life of Johnson"),
        100: StreakLine(text: "The better part of one's life consists of his friendships.",
                        author: "Abraham Lincoln, in a letter, 1849"),
        200: StreakLine(text: "Two are better than one … for if they fall, the one will lift up his fellow.",
                        author: "Ecclesiastes 4:9–10"),
        365: StreakLine(text: "Without friends no one would choose to live, though he had all other goods.",
                        author: "Aristotle, Nicomachean Ethics"),
    ]

    /// Every 100 days after a year.
    private static let later: [StreakLine] = [
        StreakLine(text: "A friend may well be reckoned the masterpiece of nature.", author: "Ralph Waldo Emerson"),
        StreakLine(text: "The better part of one's life consists of his friendships.", author: "Abraham Lincoln, in a letter, 1849"),
        StreakLine(text: "A man, Sir, should keep his friendship in constant repair.",
                   author: "Samuel Johnson, in Boswell's Life of Johnson"),
    ]

    /// The line for the day the streak reaches `day`. A milestone always gets its quote. Otherwise consecutive days
    /// always take different lines: the mix takes its 3 kinds of line in turn, and a single list moves on by one
    /// each day.
    static func line(day: Int, mode: LineMode, kind: CatchUpKind) -> StreakLine {
        if let m = milestone(day) { return m }
        switch mode {
        case .about: return pick(about(kind), day)
        case .general: return pick(general, day)
        case .mix:
            let lists = [stats(kind), about(kind), general]
            return pick(lists[day % 3], day / 3)
        }
    }

    private static func pick(_ lines: [StreakLine], _ n: Int) -> StreakLine { lines[n % lines.count] }
}

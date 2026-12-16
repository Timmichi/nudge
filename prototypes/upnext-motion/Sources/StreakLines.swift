import Foundation

// MARK: One short line each time the streak goes up (Tim, 2026-12-16): something to hold onto.
// Either about what you did yesterday with a friend (by what it counted as), or a general line about friendship.
// Written to docs/copy.md: plain, no em dashes, no slogans.
// Lines without an author are written for Nudge. Quotes with an author are public domain (old proverbs, and writers
// who died long ago); no lyrics or lines from modern games, films or books.

struct StreakLine: Equatable {
    let text: String
    var author: String? = nil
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

    /// General lines about friendship.
    static let general: [StreakLine] = [
        StreakLine(text: "The only way to have a friend is to be one.", author: "Ralph Waldo Emerson"),
        StreakLine(text: "A friend is, as it were, a second self.", author: "Cicero"),
        StreakLine(text: "A true friend is the best possession.", author: "Benjamin Franklin"),
        StreakLine(text: "Friendship is a single soul dwelling in two bodies.", author: "Aristotle"),
        StreakLine(text: "Hold a true friend with both your hands.", author: "Nigerian proverb"),
        StreakLine(text: "One more day of keeping up with your friends."),
        StreakLine(text: "Somebody heard from you yesterday."),
        StreakLine(text: "Little and often is how friendships grow."),
        StreakLine(text: "Your friends notice when you keep showing up."),
        StreakLine(text: "Another day you made time for someone."),
    ]

    /// The line for the day the streak reaches `day`. Consecutive days always take different lines, because the
    /// index moves on by one each day.
    static func line(day: Int, about kind: CatchUpKind?) -> StreakLine {
        let lines = kind.map(about) ?? general
        return lines[day % lines.count]
    }
}

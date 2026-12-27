import Foundation
import NudgeUI

/// How a friend who's due shows on Today (specs/008-stars-streak, "Due days on Today"; board a1 to a5): one bubble,
/// "Catch up with Leo", with Nudge's suggestion under it; or the promise that stands in for it, with the same label.
extension TodayBoard.Item {
    /// "Due today", then "1 day late". On a promise it says so only when it stands in for a friend's due day (with its time,
    /// as the label takes the small line's place), or its own day has gone by. nil keeps the server's own small line.
    func dueLabel(on today: String) -> String? {
        if let daysLate { return Self.late(daysLate) }
        if let promise {
            guard promise.day <= today, promise.friends.contains(where: { $0.rhythmDueOn == today }) else { return nil }
            return promise.time.map { "Due today · \(PromiseItem.clock($0))" } ?? "Due today"
        }
        // The server says "due tonight" from 6 PM.
        return kind == .rhythm && (label.hasSuffix("due today") || label.hasSuffix("due tonight")) ? "Due today" : nil
    }

    /// The line under "Catch up with Leo" on its sheet: "Due today. Anything you do counts."
    func dueDetail(on today: String) -> String {
        [dueLabel(on: today).map { "\($0)." }, "Anything you do counts."].compactMap(\.self).joined(separator: " ")
    }

    /// Under the days to promise, each after the due day: a promise doesn't move it (specs/008-stars-streak). nil when
    /// nothing is due, as after you let go of a promise: then no day is late.
    func promiseIsLate(on today: String) -> String? {
        guard kind == .rhythm, dueLabel(on: today) != nil, let friend = friends.first.map({ plainName($0.shortName) })
        else { return nil }
        return daysLate == nil
            ? "\(friend) is due today, so \(friend) would be late first." : "\(friend) stays late until then."
    }

    /// "1 day late", "3 days late".
    static func late(_ days: Int) -> String { days == 1 ? "1 day late" : "\(days) days late" }

    /// "Catch up with Leo" for a friend who's due, whatever the suggestion is; anything else says what to do.
    var bubbleTitle: String {
        guard kind == .rhythm, let friend = friends.first else { return title }
        return "Catch up with \(plainName(friend.shortName))"
    }

    /// The suggestion under "Catch up with Leo": "Maybe ask about the new job", or your own words as you wrote them.
    var bubbleLine: String? {
        guard kind == .rhythm, let nudge else { return line }
        guard !title.isEmpty else { return nil }
        return nudge.yours ? title : "Maybe \(midSentence(title))"
    }

    /// "Up to 40": a due friend's bubble shows the most it can add, since what you do is still open. The week's limit
    /// never lowers it (spec, "Stars"). nil for any other bubble.
    var starsUpTo: Int? { kind == .rhythm ? CountsAs.worth.values.max() : nil }

    /// What the bubble shows: its kind's stars, and Kept your word on a promise that can still earn it (board a1: "Call
    /// Mom" says 30). The API sends the two apart.
    var starsShown: Int { stars + (promise?.keptYourWord == true ? promise?.bonusStars ?? 0 : 0) }

    /// "Ask about…" → "ask about…" after "Maybe"; a word written in capitals ("FaceTime", "DM"), "I" and the friend's
    /// own name ("Leo's new job") stay as they are.
    private func midSentence(_ words: String) -> String {
        let first = words.prefix { !$0.isWhitespace }
        let word = first.prefix { $0.isLetter }
        let names = friends.flatMap { plainName($0.shortName).split(separator: " ") }
        guard first.dropFirst().allSatisfy({ !$0.isUppercase }), word != "I", !names.contains(word) else {
            return words
        }
        return words.prefix(1).lowercased() + words.dropFirst()
    }
}

extension CountsAs {
    /// What each kind is worth: the same numbers as `starsFor` in the API (rules/stars.ts).
    var stars: Int {
        switch self {
        case .text, .thinkOfThem: 10
        case .call, .play: 20
        case .give, .help, .meetUp: 40
        }
    }

    static let worth = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.stars) })
}

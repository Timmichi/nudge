import Foundation
import NudgeUI

/// What Today's bubbles say (specs/004-today, "The words on a bubble"): a friend who's due has one bubble, "Catch up"
/// under their chip, with Nudge's suggestion under it; a promise says it's for today, and its time.
extension TodayBoard.Item {
    /// "Due today" on a catch-up ("Due tonight" `pastMidnight`, until the day ends at 3 AM), and "1 day late" on anything
    /// late. nil when it's neither.
    func dueLabel(on today: String, pastMidnight: Bool = false) -> String? {
        if let daysLate { return Self.late(daysLate) }
        // The server says "due tonight" from 6 PM.
        guard kind == .rhythm, label.hasSuffix("due today") || label.hasSuffix("due tonight") else { return nil }
        return pastMidnight ? "Due tonight" : "Due today"
    }

    /// The bubble's small line in maroon: `dueLabel`, or "Due Fri" on a catch-up for a later day.
    func bubbleLabel(on today: String, pastMidnight: Bool = false) -> String? {
        if let due = dueLabel(on: today, pastMidnight: pastMidnight) { return due }
        guard kind == .rhythm, let due = label.range(of: "due ") else { return nil }
        return "Due \(label[due.upperBound...])"
    }

    /// The small line when there's no `bubbleLabel`: "Promise · Today, 7 PM" on a promise for today. A catch-up still
    /// open after you let go of a promise isn't due, so it has none.
    func bubbleEyebrow(on today: String) -> String {
        if kind == .rhythm { return "" }
        guard let promise, promise.day == today else { return label }
        return promise.time.map { "Promise · Today, \(PromiseItem.clock($0))" } ?? "Promise · Today"
    }

    /// The line under the title of its sheet: "Due today. Anything you do counts."
    func dueDetail(on today: String, pastMidnight: Bool = false) -> String {
        [dueLabel(on: today, pastMidnight: pastMidnight).map { "\($0)." }, "Anything you do counts."]
            .compactMap(\.self).joined(separator: " ")
    }

    /// Under the days to promise, each after the due day: a promise doesn't move it (specs/008-stars-streak). nil when
    /// nothing is due, as after you let go of a promise: then no day is late.
    func promiseIsLate(on today: String, pastMidnight: Bool = false) -> String? {
        guard kind == .rhythm, dueLabel(on: today) != nil, let friend = friends.first.map({ plainName($0.shortName) })
        else { return nil }
        return daysLate == nil
            ? "\(friend) is due \(pastMidnight ? "tonight" : "today"), so \(friend) would be late first."
            : "\(friend) stays late until then."
    }

    /// "1 day late", "3 days late".
    static func late(_ days: Int) -> String { days == 1 ? "1 day late" : "\(days) days late" }

    /// "Catch up with Leo", the title of a due friend's sheet, whatever the suggestion is.
    var sheetTitle: String {
        guard kind == .rhythm, let friend = friends.first else { return title }
        return "Catch up with \(plainName(friend.shortName))"
    }

    /// "Catch up" for a friend who's due: their chip is right above it. Anything else says what to do.
    var bubbleTitle: String { kind == .rhythm ? "Catch up" : title }

    /// The line under "Catch up": Nudge's suggestion, or your own words.
    var bubbleLine: String? {
        guard kind == .rhythm else { return line }
        return title.isEmpty ? nil : title
    }

    /// The line under "Catch up" is Nudge's, not your own words.
    var nudgeSays: Bool { kind == .rhythm && nudge?.yours == false }

    /// Whether it's part of finishing the day: Nudge's own nudge is optional.
    var counts: Bool { kind != .justInTime }

    /// "Up to 40": a due friend's bubble shows the most it can add, since what you do is still open. The week's limit
    /// never lowers it (spec, "Stars"). nil for any other bubble.
    var starsUpTo: Int? { kind == .rhythm ? CountsAs.worth.values.max() : nil }

    /// What the bubble shows: its kind's stars, and Kept your word on a promise that can still earn it (board a1: "Call
    /// Mom" says 30). The API sends the two apart.
    var starsShown: Int { stars + (promise?.keptYourWord == true ? promise?.bonusStars ?? 0 : 0) }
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

import Foundation
import NudgeUI

/// The question when a repeating promise's date closes with changes (specs/016-repeats, rule 7; board "Exploring ·
/// repeats and new day", frame 10): this date, or every date from today on. Worked out once, as the card closes.
struct RepeatQuestion: Equatable, Sendable {
    struct Choice: Equatable, Sendable {
        let title: String
        let detail: String
    }

    let title: String
    let message: String
    let justThis: Choice
    let everyDate: Choice

    /// - Parameters:
    ///   - rule: the repeat's own time and coming dates; nil when Coming up couldn't be read.
    ///   - todayHasOne: the repeat has a promise today, which a change for every date changes too.
    init(
        _ promise: PromiseItem, _ repeats: PromiseItem.Repeats, from before: PromiseCalls.Fields,
        to after: PromiseCalls.Fields, rule: PromiseCalls.RepeatDates?, today: String, todayHasOne: Bool
    ) {
        var moved = before
        moved.day = after.day
        (moved.time, moved.partOfDay) = (after.time, after.partOfDay)
        // Named only when nothing else changed and there is a time to name.
        let newTime =
            moved.sameAsSent(after)
            ? after.time.map(PromiseItem.clock) ?? after.partOfDay.map { "the \($0.rawValue)" } : nil
        // "at 6 PM", "in the evening"
        let ruleTime =
            (rule == nil ? before.time : rule?.time).map { "at \(PromiseItem.clock($0))" }
            ?? (rule == nil ? before.partOfDay : rule?.partOfDay).map { "in the \($0.rawValue)" }
        let every = Self.every(repeats.words)

        title = newTime.map { "Move \(before.text) to \($0)?" } ?? "Change \(before.text)?"
        message = "\(promise.sentence ?? promise.text) is \(every)" + (ruleTime.map { " \($0)." } ?? ".")

        let stay = newTime == nil ? "stay as they are" : ruleTime.map { "stay \($0)" } ?? "stay as they are"
        // Before a later date there are others too, so from its card they're all "the others".
        let others =
            before.day != today
            ? "The others"
            : rule?.days.filter { $0 > today }.min().map { "\(Self.date($0)) and later" } ?? "Later ones"
        justThis = Choice(title: "Just \(Self.day(before.day))", detail: "\(others) \(stay)")

        let first = todayHasOne ? "Today's" : "This one"
        // "Every month on the 5th from now" would read as five days away.
        let from = repeats.words.hasPrefix("Every month") ? "month" : String(every.dropFirst("every ".count))
        everyDate = Choice(
            title: "Every \(from) from now",
            detail: newTime.map { "\(first) moves to \($0) too" } ?? "\(first) changes too")
    }

    /// The server's words for how it repeats, inside a sentence: "Every Tue" is "every Tuesday", "Weekdays" "every
    /// weekday", "Mon, Wed, Fri" "every Mon, Wed, Fri".
    static func every(_ words: String) -> String {
        if let weekday = StopRepeatingSheet.weekday(words) { return "every \(weekday)" }
        if words == "Weekdays" { return "every weekday" }
        return "every " + (words.hasPrefix("Every ") ? String(words.dropFirst("Every ".count)) : words)
    }

    /// "Tue Dec 22".
    static func day(_ day: String) -> String { "\(LocalDay.words(day, .dateTime.weekday(.abbreviated))) \(date(day))" }

    private static func date(_ day: String) -> String { LocalDay.words(day, .dateTime.month(.abbreviated).day()) }
}

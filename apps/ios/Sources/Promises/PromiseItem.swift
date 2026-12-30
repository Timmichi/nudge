import Foundation
import NudgeUI

/// A promise as its card shows it, from any answer that carries one: Today, Coming up, or a change just saved
/// (specs/005-promises, "A promise reads").
struct PromiseItem: Codable, Equatable, Sendable, Identifiable {
    /// A friend on the promise, with where their part stands.
    struct Friend: Codable, Equatable, Sendable {
        let id: String
        /// "Sam", or "Sam K." when two friends are called Sam.
        let shortName: String
        let contactId: String?
        /// `open`, `done`, `cancelled`, `missed`, `friend_cancelled`…, the API's words.
        let state: String
        /// While this promise alone keeps their rhythm: the last day it can move to and still renew it (Today only).
        var rhythmDueOn: String? = nil
    }

    /// How the promise repeats (specs/016-repeats): in the server's words ("Every Tue"), and the repeat's own id.
    struct Repeats: Codable, Equatable, Sendable {
        let words: String
        let regularId: String
    }

    var id: String
    let text: String
    let details: String
    let countsAs: CountsAs
    /// "2026-12-19".
    let day: String
    /// Clock time, "18:00"; nil when it has none.
    let time: String?
    let place: String?
    /// The Kept your word bonus is still on offer (never moved, kept on or before its day).
    let keptYourWord: Bool
    let state: String
    /// In the order they were put on.
    let friends: [Friend]
    /// Its day as first set: moved back to it, a promise that offered the bonus offers it again; nil when not sent.
    var firstDay: String? = nil
    /// The Kept your word bonus per friend, the server's own; on Today, what keeping it now would still add.
    var bonusStars = 0
    /// Its Remind me row's reminder (specs/012-reminders, spec 7); nil when the server didn't send one.
    var reminder: ReminderItem?
    /// The server's one-line line ("Text Jane", "Hotpot with Ingrid +2"; docs/copy.md, "Names in sentences"); nil on
    /// one made on the phone the server hasn't answered for yet.
    var shortSentence: String? = nil
    /// The server's whole line ("Gym with Priya, Noah and Sam"), for a question's title; nil as above.
    var sentence: String? = nil
    /// One date of a promise that repeats; nil when it doesn't.
    var repeats: Repeats? = nil
    /// The part of its day it's for, when it has one instead of a time (specs/012-reminders, point 7).
    var partOfDay: DayPart? = nil

    /// What a one-line spot shows (a sheet's eyebrow, the Called off pill): the server's line, or the words alone.
    var line: String { shortSentence ?? text }

    /// Its bubble's small line, as the server words it: "Promise · 6 PM".
    var label: String { (["Promise"] + [when].compactMap { $0 }).joined(separator: " · ") }

    /// Remind me is on: the bubble shows a small bell.
    var reminds: Bool { reminder?.on == true }

    /// Friends whose part is still open: the ones it can be kept or called off for.
    var openFriends: [Friend] { friends.filter { $0.state == "open" } }

    /// "Sam", "Sam & Priya", "Sam, Priya & Leo".
    static func joined(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " & " + last
    }

    /// "Go for a run · 7 AM": what and when, under the day picker and in "Already on Tue".
    var titleWithTime: String { when.map { "\(text) · \($0)" } ?? text }

    /// When on its day: "6 PM", "Evening"; nil for any time.
    var when: String? { time.map(Self.clock) ?? partOfDay?.title }

    /// "18:00" → "6 PM", "18:30" → "6:30 PM", as the server words a bubble's time.
    static func clock(_ time: String) -> String {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return time }
        let hour = parts[0] % 12 == 0 ? 12 : parts[0] % 12
        let minutes = parts[1] == 0 ? "" : String(format: ":%02d", parts[1])
        return "\(hour)\(minutes) \(parts[0] < 12 ? "AM" : "PM")"
    }
}

extension PromiseItem {
    /// nil for anything but a promise with a day (a nudge, "We caught up").
    init?(
        id: String, isPromise: Bool, text: String, details: String, countsAs: String, day: String?, time: String?,
        place: String?, keptYourWord: Bool, state: String, friends: [Friend], firstDay: String? = nil,
        bonusStars: Int = 0, shortSentence: String? = nil
    ) {
        guard isPromise, let day, let kind = CountsAs(rawValue: countsAs) else { return nil }
        self.init(
            id: id, text: text, details: details, countsAs: kind, day: day, time: time, place: place,
            keptYourWord: keptYourWord, state: state, friends: friends, firstDay: firstDay, bonusStars: bonusStars,
            shortSentence: shortSentence)
    }

    /// From an answer's `Bubble` (Coming up, a change, a keep).
    init?(_ bubble: Components.Schemas.Bubble) {
        self.init(
            id: bubble.id, isPromise: bubble.kind == .promise, text: bubble.text, details: bubble.details,
            countsAs: bubble.countsAs.rawValue, day: bubble.day, time: bubble.time, place: bubble.place,
            keptYourWord: bubble.keptYourWord, state: bubble.state.rawValue,
            friends: bubble.friends.map {
                Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId, state: $0.state.rawValue)
            }, firstDay: bubble.firstDay, bonusStars: bubble.bonusStars, shortSentence: bubble.shortSentence)
        reminder = bubble.reminder.map { ReminderCalls.item($0.value1) }
        sentence = bubble.sentence
        repeats = bubble._repeat.map { Repeats($0.value1) }
        partOfDay = bubble.partOfDay.flatMap { DayPart(rawValue: $0.rawValue) }
    }
}

extension PromiseItem.Repeats {
    init(_ one: Components.Schemas.RepeatOfOne) { self.init(words: one.words, regularId: one.regularId) }
}

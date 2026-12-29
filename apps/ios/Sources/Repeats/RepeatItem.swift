import NudgeUI
import SwiftUI

/// One thing that repeats, a promise or a reminder, and its next date still to do (specs/016-repeats, rule 9).
struct RepeatItem: Identifiable, Equatable {
    let id: String
    /// Everyone on it, in order; empty for Just me.
    let friendIds: [String]
    /// What, as made ("Gym").
    let text: String
    let details: String
    /// nil for a reminder.
    let countsAs: CountsAs?
    /// "18:00"; nil with none.
    let time: String?
    /// How often, in the server's words ("Every Tue").
    let words: String
    /// The next date still to do ("2026-12-29").
    let next: String
    /// The next date's pings, soonest first; none with Remind me off.
    let pings: [ReminderItem.Ping]
    /// Where; nil with none.
    var place: String? = nil
    /// Its card's Remind me, for the next date: the switch, and the pings also while it's off.
    var reminder: ReminderItem? = nil
    /// The server's one-line line ("Gym with Priya", "Hotpot with Ingrid +2"; docs/copy.md, "Names in sentences").
    var shortSentence: String? = nil
    /// The part of the day a promise's dates are for, when they have one instead of a time.
    var partOfDay: DayPart? = nil

    /// What a date of it not made yet says, as a made one does: the server's line, or the words alone.
    var line: String { shortSentence ?? text }

    var isPromise: Bool { countsAs != nil }
}

extension RepeatItem {
    /// nil for one that has stopped or ended: it has no next date. A copy read offline can be days old, so the next
    /// date is the first from `day` on.
    init?(_ regular: Components.Schemas.Regular, from day: String = NudgeDay.of(.now)) {
        guard let next = regular.nextDates.map({ $0.first { $0 >= day } }) ?? regular.next else { return nil }
        // One before 3 AM is on the calendar day after its Nudge day, as the server makes it (rules/repeats.ts,
        // `pingsOn`).
        let part = regular.partOfDay.flatMap { DayPart(rawValue: $0.rawValue) }
        let rules =
            regular.remind.pings?.map { (daysBefore: $0.daysBefore, time: $0.time) }
            ?? Self.usual(time: regular.time, part: part, promise: regular.countsAs != nil)
        let pings = rules.map { rule in
            let day = LocalDay.adding(-rule.daysBefore, to: next)
            let ping = ReminderItem.Ping(day: day, time: rule.time)
            return NudgeDay.of(ping: ping) == day
                ? ping : ReminderItem.Ping(day: LocalDay.adding(1, to: day), time: rule.time)
        }
        .sorted { ($0.day, $0.time) < ($1.day, $1.time) }
        self.init(
            id: regular.id, friendIds: regular.friendIds, text: regular.text, details: regular.details,
            countsAs: regular.countsAs.flatMap { CountsAs(rawValue: $0.rawValue) }, time: regular.time,
            words: regular.words, next: next,
            pings: regular.remind.on ? pings : [], place: regular.place,
            reminder: ReminderItem(
                id: regular.id, friendId: regular.friendIds.first, what: regular.text, details: regular.details,
                happensOn: next, day: next, pings: pings, on: regular.remind.on, regularId: regular.id),
            shortSentence: regular.shortSentence, partOfDay: part)
    }

    /// The pings of a repeat with none of its own, as the server makes them (rules/repeats.ts `pingsOn`,
    /// rules/reminders.ts `defaultPromisePings`): a reminder's at its time; a promise's an hour before it, at its
    /// part of the day's own time, or at 9 AM with neither.
    static func usual(time: String?, part: DayPart?, promise: Bool) -> [(daysBefore: Int, time: String)] {
        guard let time else { return promise ? [(0, part?.remindsAt ?? "09:00")] : [] }
        guard promise, let hour = Int(time.prefix(2)) else { return [(0, time)] }
        // An hour before 3:30 AM is still the night before.
        return [
            (hour == BottomLine.dayStartsAtHour ? 1 : 0, String(format: "%02d", (hour + 23) % 24) + time.dropFirst(2))
        ]
    }

    /// The line under what: who, then how often ("Just me · Every day", "For Mom · Every Sun", "With Priya +2 · Every
    /// Tue"). How often alone while a friend on it isn't loaded, never "Just me" for a friend's.
    func detail(friends: [FriendItem]) -> String {
        guard friends.count == friendIds.count else { return words }
        let names = friends.map { plainName($0.name) }
        guard let first = names.first else { return "Just me · \(words)" }
        guard isPromise else { return "For \(first) · \(words)" }
        return "With \(names.count > 2 ? "\(first) +\(names.count - 1)" : PromiseItem.joined(names)) · \(words)"
    }

    /// "Next: today", "Next: tomorrow", "Next: Sun, Dec 27". `today` is the Nudge day, which ends at 3 AM. With a ping
    /// beside it, the ping's day on the clock (spec 012, item 4): Sunday's 1 AM ping is "Next: Mon, Dec 28".
    func nextWords(today: String) -> String {
        let day = firstPing?.day ?? next
        if day == today { return "Next: today" }
        let tomorrow = firstPing.map { ReminderWords.isTomorrow($0, today: today) }
        if tomorrow ?? (day == LocalDay.adding(1, to: today)) { return "Next: tomorrow" }
        return "Next: \(ReminderWords.happens(day))"
    }

    /// The time beside its next date, "9 AM" or "Evening": a reminder's first ping on the day itself, else its own.
    var clock: String? {
        (firstPing?.time ?? time).map(PromiseItem.clock) ?? partOfDay?.title
    }

    /// A reminder's first ping of its next date.
    private var firstPing: ReminderItem.Ping? {
        isPromise ? nil : pings.first { NudgeDay.of(ping: $0) == next }
    }

    /// Search in Coming up: its words, details and friends' names, and the line its row shows.
    func matches(_ typed: String, friends: [FriendItem]) -> Bool {
        ([text, line, details] + friends.map(\.fullName)).contains { $0.localizedStandardContains(typed) }
    }
}

/// A `RepeatItem` in a list of what repeats; with an `action` it's a button.
struct RepeatItemRow: View {
    let item: RepeatItem
    let today: String
    let friend: (String) -> FriendItem?
    let photos: ContactPhotos
    var action: (() -> Void)? = nil

    var body: some View {
        let friends = item.friendIds.compactMap(friend)
        RepeatRow(
            what: item.text, detail: item.detail(friends: friends), next: item.nextWords(today: today),
            time: item.clock, people: friends.map(photos.person), action: action)
    }
}

extension ContactPhotos {
    /// A friend as a row's face.
    func person(_ friend: FriendItem) -> Bubble.Person {
        Bubble.Person(name: friend.fullName, shortName: friend.name, photo: photo(for: friend.contactId))
    }
}

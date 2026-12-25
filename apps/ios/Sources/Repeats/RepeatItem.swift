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

    var isPromise: Bool { countsAs != nil }
}

extension RepeatItem {
    /// nil for one that has stopped or ended: it has no next date.
    init?(_ regular: Components.Schemas.Regular) {
        guard let next = regular.next else { return nil }
        // Pings left out are one at its time. One before 3 AM is on the calendar day after its Nudge day. Both as the
        // server makes them (rules/repeats.ts, `pingsOn`).
        let rules =
            regular.remind.pings?.map { (daysBefore: $0.daysBefore, time: $0.time) }
            ?? regular.time.map { [(daysBefore: 0, time: $0)] } ?? []
        let pings = rules.map { rule in
            let day = LocalDay.adding(-rule.daysBefore, to: next)
            let ping = ReminderItem.Ping(day: day, time: rule.time)
            return NudgeDay.of(ping: ping) == day
                ? ping : ReminderItem.Ping(day: LocalDay.adding(1, to: day), time: rule.time)
        }
        self.init(
            id: regular.id, friendIds: regular.friendIds, text: regular.text, details: regular.details,
            countsAs: regular.countsAs.flatMap { CountsAs(rawValue: $0.rawValue) }, time: regular.time,
            words: regular.words, next: next,
            pings: regular.remind.on ? pings.sorted { ($0.day, $0.time) < ($1.day, $1.time) } : [])
    }

    /// The time beside its next date, "9 AM": a reminder's first ping on the day itself, else its time.
    var clock: String? {
        let ping = isPromise ? nil : pings.first { NudgeDay.of(ping: $0) == next }
        return (ping?.time ?? time).map(PromiseItem.clock)
    }

    /// Search in Coming up: its words, details and friends' names.
    func matches(_ typed: String, friends: [FriendItem]) -> Bool {
        ([text, details] + friends.map(\.fullName)).contains { $0.localizedStandardContains(typed) }
    }
}

extension ContactPhotos {
    /// A friend as a row's face.
    func person(_ friend: FriendItem) -> Bubble.Person {
        Bubble.Person(name: friend.fullName, shortName: friend.name, photo: photo(for: friend.contactId))
    }
}

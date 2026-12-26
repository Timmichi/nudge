import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The chat's words and rules that need no server (specs/010-nudge-agent).
struct ChatTests {
    private func promise(_ what: String = "Dinner with Noah", friends: [String] = ["n1"], day: String? = "2026-12-18")
        -> ProposedCard
    {
        ProposedCard(
            kind: .promise, what: what, details: "", day: day, time: "19:00", countsAs: "meet_up", friendIds: friends,
            unknownNames: [], pings: [], needed: [])
    }

    /// "make it Sunday" names Noah's dinner again: the same card. "and call Mom" and "also coffee with Noah" are new
    /// ones, and so is each of three ideas. Break: matching by kind or friend alone, so a new card overwrites another.
    @Test func aChangeFindsTheSameCard() {
        let dinner = promise()
        #expect(dinner.isSameThing(as: promise(day: "2026-12-20")))
        #expect(dinner.isSameThing(as: promise(friends: ["n1", "s1"])))
        #expect(!dinner.isSameThing(as: promise("Call Mom", friends: ["m1"])))
        // "also coffee with Noah": Noah again, new words, a new card.
        #expect(!dinner.isSameThing(as: promise("Coffee with Noah")))
        var reminder = dinner
        reminder.kind = .reminder
        #expect(!dinner.isSameThing(as: reminder))
        // Three ideas have no friend on them: each is its own card.
        #expect(!promise("Cook for Noah", friends: []).isSameThing(as: promise("Go climbing", friends: [])))
    }

    /// The change line under your words says what changed, two things at most (spec 010, item 5). Break: no words for
    /// a day change, or a reminder that only moved with its promise's day getting words of its own.
    @Test func theChangeLineSaysWhatChanged() {
        var before = promise()
        before.pings = [.init(day: "2026-12-18", time: "18:00")]
        var after = before
        after.day = "2026-12-20"
        after.pings = [.init(day: "2026-12-20", time: "18:00")]
        #expect(
            ChatWords.change(from: before, to: after, today: "2026-12-16", name: { _ in "Sam" }) == "Moved to Sun 20")
        after.friendIds = ["n1", "s1"]
        after.time = "20:00"
        #expect(
            ChatWords.change(from: before, to: after, today: "2026-12-16", name: { _ in "Sam" })
                == "Moved to Sun 20, Time 8 PM and more")
    }

    /// A promise's Remind me changed by talking gets its words too, as its row shows it. Break: "No change" under
    /// "remind me at 5 instead".
    @Test func theChangeLineSaysAPromisesNewReminder() {
        var before = promise()
        before.pings = [.init(day: "2026-12-18", time: "18:00")]
        var after = before
        let line = { ChatWords.change(from: before, to: after, today: "2026-12-16", name: { _ in "Sam" }) }
        after.pings = [.init(day: "2026-12-18", time: "17:00")]
        #expect(line() == "Reminder 5 PM")
        after.pings = [.init(day: "2026-12-17", time: "18:00")]
        #expect(line() == "Reminder Thu 17 6 PM")
        after.pings = []
        #expect(line() == "Usual reminder")
    }

    /// The chat starts fresh at 3 AM (spec 010, "One running chat"). Break: a chat at 1 AM counted as the new day.
    @Test func theChatsDayStartsAt3AM() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let late = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 2, minute: 30)))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 3)))
        #expect(ChatDay.of(late, calendar: calendar) == "2026-12-16")
        #expect(ChatDay.of(morning, calendar: calendar) == "2026-12-17")
    }

    /// The card's words (frames Tell/review, Tell/one-thing) and the one line it becomes. Break: the saved line
    /// losing its day, or a stranger's name left off the card.
    @Test func aCardIsWordedAsTheFramesShow() {
        var card = promise()
        card.unknownNames = ["Lily"]
        let words = ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-15")
        #expect(words.eyebrow == "New promise · Noah & Lily")
        #expect(words.day == "Fri, Dec 18")
        #expect(words.saved == "Promised · Dinner with Noah · Fri 18, 7 PM")
        #expect(!card.ready)
    }

    /// Design A (Tim, 2026-12-22): the chat's reminder card reads like the reminder card, its day and then each ping
    /// as a sentence from that day; a day with no time has no ping. Break: the old "Happens" and "Remind me" rows, or a
    /// ping made up for a day alone.
    @Test func aReminderCardShowsItsDayAndPingSentences() {
        var card = promise()
        card.kind = .reminder
        card.day = "2026-12-18"
        card.time = nil
        card.pings = [.init(day: "2026-12-17", time: "18:00"), .init(day: "2026-12-18", time: "09:00")]
        let words = ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-15")
        #expect(words.reminderDay == "Due Fri, Dec 18")
        #expect(
            words.pings == ["Pings you the day before · Thu, Dec 17 at 6 PM", "Pings you that day at 9 AM"])
        // No day given: the last ping's day, so its date shows. Break: "No day yet" over "Pings you that day".
        card.day = nil
        #expect(ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-15").reminderDay == "Due Fri, Dec 18")
        // A day with no ping can be saved. Break: Remind me off, with no reason given.
        card.day = "2026-12-18"
        card.pings = []
        #expect(card.ready)
        let dayOnly = ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-15")
        #expect(dayOnly.pings.isEmpty && dayOnly.pingQuestion == nil)
        // One Nudge still needs a time for can't be saved, and says what's missing. Break: "No day yet" or "No ping" over
        // a Remind me that does nothing.
        card.needed = ["pings"]
        #expect(!card.ready)
        #expect(
            ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-15").pingQuestion == "When should it ping?")
    }
}

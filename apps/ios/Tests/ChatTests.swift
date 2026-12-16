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

    /// Spec 010, decision 9: split at line breaks and sentence ends, each line at most 500, a longer sentence at its
    /// last space before 500, or at 500 with no space; every character kept but the spaces between lines; 500 as the
    /// server counts (an emoji is 2). Break: cutting at 500 mid-word when there's a space, dropping what's past 500, or
    /// a line of emoji the server refuses as too long.
    @Test func savedAsANoteSplitsWithoutLosingAWord() {
        let long = String(repeating: "word ", count: 120) + "end."
        let unbroken = String(repeating: "x", count: 1_200)
        let lines = NoteLines.split("Noah got the job. He starts Monday!\n\(long)\n\(unbroken)")
        #expect(lines.prefix(2) == ["Noah got the job.", "He starts Monday!"])
        #expect(lines.allSatisfy { $0.count <= 500 })
        // The server counts UTF-16 units: 300 emoji are 600, so 250 fit on a line.
        #expect(NoteLines.split(String(repeating: "😀", count: 300)).map(\.count) == [250, 50])
        // The 604-character sentence breaks after a whole word.
        #expect(lines[2] == String(repeating: "word ", count: 100).trimmingCharacters(in: .whitespaces))
        #expect(lines[3] == String(repeating: "word ", count: 20) + "end.")
        #expect(
            lines.suffix(3) == [
                String(repeating: "x", count: 500), String(repeating: "x", count: 500),
                String(repeating: "x", count: 200),
            ])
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
        let words = ChatCardWords(card, name: { _ in "Noah" }, today: "2026-12-16")
        #expect(words.eyebrow == "New promise · Noah & Lily")
        #expect(words.day == "Fri, Dec 18")
        #expect(words.saved == "Promised · Dinner with Noah · Fri 18, 7 PM")
        #expect(!card.ready)
    }
}

import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A repeating promise opened from Coming up (specs/016-repeats, rules 6, 7 and 9): Gym with Priya, every Tuesday at
/// 6 PM, next on Jan 5, too far ahead to be made yet.
@MainActor struct OpenRepeatTests {
    private let clock = ManualClock()
    private static let gym =
        #"{"id":"r1","friendIds":["priya"],"text":"Gym","shortSentence":"Gym with Priya","details":"Bring a towel","#
        + #""countsAs":"meet_up","#
        + #""place":"Fifth Street","time":"18:00","#
        + #""repeat":{"every":"week","interval":1,"weekdays":[2],"startsOn":"2026-12-22"},"words":"Every Tue","#
        + #""next":"2027-01-05","remind":{"on":false,"pings":[{"daysBefore":1,"time":"09:00"}]},"#
        + #""endedAt":null,"recent":null}"#
    private static let skipped = FakeServer.Answer.json(
        .ok, #"{"askToEnd":false,"bubbleId":"p9","changeId":"c9"}"#)
    private static let secondSkipped = FakeServer.Answer.json(
        .ok, #"{"askToEnd":true,"bubbleId":"p9","changeId":"c9"}"#)
    private static let undone = FakeServer.Answer.json(
        .ok, StopRepeatingTests.gym("p9", "2027-01-05"))
    private static let today = StopRepeatingTests.today([])

    private static let priya = FriendItem(
        id: "priya", name: "Priya", firstName: "Priya", middleName: nil, lastName: "Lee", contactId: "c-priya",
        rhythmDays: nil, birthday: nil, pips: 3, onBreak: nil, status: "")

    /// The repeat as Coming up reads it.
    private func repeating(_ gym: String = gym) async throws -> RepeatItem {
        let store = ComingUpStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"),
                transport: StubTransport(
                    json: #"{"days":[],"months":[],"noDayYet":[],"repeating":[\#(gym)]}"#),
                accessToken: { realToken }))
        await store.load()
        return try #require(store.repeating.first)
    }

    private func notMade() async throws -> PromiseItem {
        try #require(try await repeating().card(made: [], friends: [Self.priya], today: "2026-12-22"))
    }

    private func store(then answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        await StopRepeatingTests.store(Self.today, then: answers, clock: clock)
    }

    /// Opens the card of a date not made yet, makes `change`, and closes it with `close`.
    private func edit(
        _ store: TodayStore, _ change: (inout PromiseCalls.Fields) -> Void,
        close: (PromiseItem) async -> Void = { _ in }
    ) async throws {
        let promise = try await notMade()
        store.sheet = .card(.edit(promise))
        let edits = store.editing(promise.id, promise: true, from: .init(promise), repeating: promise)
        var fields = edits.shown
        change(&fields)
        edits.change(fields)
        store.sheet = nil
        await close(promise)
    }

    // A date already made opens its own card, with that date's words and answers. Break: the repeat's card for a promise
    // on Today, so "Already showed up" is gone and a change goes to every date without asking.
    @Test func aDateAlreadyMadeOpensItsOwnCard() async throws {
        let (store, _) = await StopRepeatingTests.store(
            StopRepeatingTests.today([], later: [StopRepeatingTests.gym("p2", "2027-01-05")]), then: [])
        let card = try await repeating().card(made: store.promises, friends: [Self.priya], today: "2026-12-22")
        #expect(card?.id == "p2")
        #expect(card?.isNotMade == false)
    }

    // One not made yet opens the repeat itself, all of it. Break: a place, friend or Remind me missing from the card,
    // or a Remind me that's off showing no time to switch back on.
    @Test func aDateNotMadeYetOpensTheRepeat() async throws {
        let card = try await notMade()
        #expect(card.isNotMade)
        #expect([card.text, card.details, card.day] == ["Gym", "Bring a towel", "2027-01-05"])
        #expect(card.time == "18:00")
        #expect(card.place == "Fifth Street")
        #expect(card.countsAs == .meetUp)
        #expect(card.friends.map(\.id) == ["priya"])
        #expect(card.line == "Gym with Priya")
        #expect(card.repeats?.words == "Every Tue")
        #expect(card.reminder?.on == false)
        #expect(card.reminder?.pings == [.init(day: "2027-01-04", time: "09:00")])
    }

    // While the friends load, its row doesn't open. Break: a card without Priya, whose next change takes Priya off
    // every date.
    @Test func itWaitsForItsFriends() async throws {
        #expect(try await repeating().card(made: [], friends: [], today: "2026-12-22") == nil)
    }

    // Up to 7 days ahead every date is made (rule 5), so one that isn't here was answered or isn't read yet: its row
    // waits. Break: today's Gym opened as the repeat, with Skip this one and no "Already showed up".
    @Test(arguments: [("2026-12-28", true), ("2026-12-29", false), ("2027-01-05", false)])
    func aDateWithin7DaysIsNeverTheRepeats(today: String, opens: Bool) async throws {
        #expect((try await repeating().card(made: [], friends: [Self.priya], today: today) != nil) == opens)
    }

    // With no times of its own, Remind me is the usual one the server will make: an hour before, or 9 AM with no time.
    // Break: 6 PM shown for a 6 PM promise that reminds you at 5 PM.
    @Test(arguments: [
        (#""18:00""#, "2027-01-05", "17:00"), ("null", "2027-01-05", "09:00"), (#""03:30""#, "2027-01-05", "02:30"),
        (#""00:30""#, "2027-01-05", "23:30"),
    ])
    func remindMeStartsAsTheUsual(time: String, day: String, at: String) async throws {
        let gym = Self.gym.replacingOccurrences(of: #""time":"18:00""#, with: #""time":\#(time)"#)
            .replacingOccurrences(of: #""pings":[{"daysBefore":1,"time":"09:00"}]"#, with: #""pings":null"#)
        #expect(try await repeating(gym).reminder?.pings == [.init(day: day, time: at)])
    }

    // A date is made up to 7 days before its day, so it only ever has its usual ping. Break: Evening picked for Jan 5
    // saying it also reminds you on Dec 29.
    @Test func aNewTimeOfDayRemindsYouOnTheDayAlone() async throws {
        let gym = Self.gym.replacingOccurrences(of: #""time":"18:00""#, with: #""time":null"#)
            .replacingOccurrences(of: #""pings":[{"daysBefore":1,"time":"09:00"}]"#, with: #""pings":null"#)
        let promise = try #require(
            try await repeating(gym).card(made: [], friends: [Self.priya], today: "2026-12-22"))
        let before = PromiseCalls.Fields(promise)
        var evening = before
        evening.partOfDay = .evening
        let now = try #require(ReminderWords.moment(.init(day: "2026-12-22", time: "10:00")))
        let shown = RemindChange().shown(on: try #require(promise.reminder), from: before, to: evening, now: now)
        #expect(shown.on)
        #expect(shown.pings == [.init(day: "2027-01-05", time: "17:00")])
    }

    // A change there means every date, so it goes to the repeat and asks nothing. Break: "Just Tue Jan 5" for a date
    // that has no promise, or a change sent to a promise that isn't there.
    @Test func aChangeGoesToEveryDateWithNoQuestion() async throws {
        let (store, server) = await store(then: [StopRepeatingTests.stopped, Self.today])
        try await edit(store) { $0.time = "19:00" }
        try await clock.until { store.inPlace["r1"] == nil }
        #expect(store.sheet == nil)
        #expect(server.changes == [#"PATCH /v1/regulars/r1 {"time":"19:00"}"#])
    }

    // Its Remind me is the repeat's, sent with its times. Break: the switch sent alone, which puts the times back to
    // the default, or a call for a reminder that no date has yet.
    @Test func remindMeGoesToTheRepeatWithItsTimes() async throws {
        let saved = FakeServer.Answer.json(.ok, #"{"regular":\#(Self.gym),"dates":[]}"#)
        let (store, server) = await store(then: [saved, saved, Self.today])
        let reminder = try #require(try await notMade().reminder)
        try await edit(store) {
            $0.remind = RemindChange(reminder, on: true, toCome: reminder.pings, from: $0, to: $0)
        }
        try await clock.until { store.inPlace["r1"] == nil }
        #expect(server.changes.allSatisfy { $0.hasPrefix("PATCH /v1/regulars/r1 ") })
        #expect(
            server.changes.last
                == #"PATCH /v1/regulars/r1 {"remind":{"on":true,"pings":[{"daysBefore":1,"time":"09:00"}]}}"#)
    }

    // The calendar offers the days the repeat can keep, and no other: for Tue Jan 5 from Dec 29 to Jan 5, and at 1 AM,
    // still the night before, a day later. Break: a day picked and then refused, or one it can keep that's faded.
    @Test(arguments: [
        ("09:00", "2026-12-29", "2027-01-05", ["2026-12-28", "2027-01-06"]),
        ("01:00", "2026-12-30", "2027-01-06", ["2026-12-29", "2027-01-07"]),
    ])
    func onlyDaysItCanKeepAreOffered(time: String, first: String, last: String, outside: [String]) {
        #expect(RemindChange.days(for: "2027-01-05", at: time) == first...last)
        func kept(_ day: String) -> Bool {
            RemindChange(pings: [.init(day: day, time: time)]).forEveryDate("2027-01-05") != nil
        }
        #expect(kept(first) && kept(last))
        #expect(!outside.contains(where: kept))
    }

    // A repeat holds times up to 7 days before. Break: one further ahead dropped with nothing said, as if it saved.
    @Test func aTimeTooEarlyIsSaid() async throws {
        let (store, server) = await store(then: [StopRepeatingTests.stopped, Self.today])
        try await edit(store) {
            $0.time = "19:00"
            $0.remind = RemindChange(pings: [.init(day: "2026-12-26", time: "09:00")])
        }
        try await clock.until { store.pill != nil }
        #expect(
            store.pill?.kind
                == .note(
                    "Couldn't save your change", detail: InPlaceEdits.why("pings_out_of_reach"), sentence: true))
        #expect(server.changes == [#"PATCH /v1/regulars/r1 {"time":"19:00"}"#])
    }

    // A save that fails keeps the change. Break: it gone, or Try again sending it to a promise that isn't there.
    @Test func tryAgainSendsItToTheRepeat() async throws {
        let (store, server) = await store(
            then: [.offline, .offline, .offline, StopRepeatingTests.stopped, Self.today])
        try await edit(store) { $0.time = "19:00" }
        try await clock.until { store.pill != nil }
        #expect(store.pill?.kind == .couldntSaveChange("Gym"))
        await store.tryAgain()
        try await clock.until { store.inPlace["r1"] == nil }
        #expect(server.changes == Array(repeating: #"PATCH /v1/regulars/r1 {"time":"19:00"}"#, count: 4))
    }

    // Skip this one: that day is called off, after what you changed, and Undo opens the promise the server made for it.
    // Break: the change lost, or Undo sent for the repeat.
    @Test func skipSavesTheChangeThenOffersUndo() async throws {
        let (store, server) = await store(
            then: [StopRepeatingTests.stopped, Self.today, Self.skipped, Self.today, Self.undone, Self.today])
        try await edit(store, { $0.time = "19:00" }, close: { await store.skipNotMade($0) })
        #expect(store.pill?.kind == .note("Called off", detail: "Gym with Priya"))
        #expect(store.sheet == nil)
        await store.undo(try #require(store.pill?.undo))
        #expect(
            server.changes == [
                #"PATCH /v1/regulars/r1 {"time":"19:00"}"#, #"POST /v1/regulars/r1/skip {"day":"2027-01-05"}"#,
                #"POST /v1/bubbles/p9/undo {"changeId":"c9"}"#,
            ])
    }

    // Rule 6, the second skip in a row: Undo first, then "Stop repeating…?" once it's gone. Break: the sheet over Undo.
    @Test func theQuestionToStopWaitsForUndo() async throws {
        let (store, _) = await store(then: [Self.secondSkipped, Self.today])
        await store.skipNotMade(try await notMade())
        #expect(store.pill?.undo != nil)
        #expect(store.sheet == nil)
        try await clock.until { store.sheet != nil }
        #expect(store.sheet?.id == "stop-repeating-r1")
    }
}

import Foundation
import Testing

@testable import Nudge

/// A repeating reminder opened from Coming up (specs/016-repeats, rules 5, 7 and 9): "Water the plants" for Priya,
/// every 2 weeks at 9 AM, next on Jan 5, too far ahead to be made yet.
@MainActor struct OpenRepeatingReminderTests {
    private static func plants(remind: String = #"{"on":true,"pings":[{"daysBefore":1,"time":"09:00"}]}"#) -> String {
        #"{"id":"r1","friendIds":["priya"],"text":"Water the plants","details":"The fern too","countsAs":null,"#
            + #""place":null,"time":"09:00","repeat":{"every":"week","interval":2,"weekdays":[2],"#
            + #""startsOn":"2026-12-22"},"words":"Every 2 weeks on Tue","next":"2027-01-05","remind":\#(remind),"#
            + #""endedAt":null,"recent":null}"#
    }

    /// The repeat as Coming up reads it, and the reminders ahead that are made.
    private func comingUp(_ plants: String = plants(), days: String = "") async throws -> (RepeatItem, [ReminderItem]) {
        let store = ComingUpStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"),
                transport: StubTransport(
                    json: #"{"days":[\#(days)],"months":[],"noDayYet":[],"repeating":[\#(plants)]}"#),
                accessToken: { realToken }))
        await store.load()
        return (try #require(store.repeating.first), store.reminders)
    }

    private func notMade() async throws -> ReminderItem {
        try #require(try await comingUp().0.reminderCard(made: [], today: "2026-12-22"))
    }

    // A date already made opens its own card, where its day can be moved. Break: the repeat's card for a reminder that
    // is made, or the one still there from a day ticked before it.
    @Test func aDateAlreadyMadeOpensItsOwnCard() async throws {
        let made =
            #"{"date":"2027-01-05","name":"Tue","items":[{"type":"reminder","reminder":{"id":"m1","friendId":"priya","#
            + #""what":"Water the plants","details":"","happensOn":"2027-01-05","day":"2027-01-05","#
            + #""pings":[{"day":"2027-01-04","time":"09:00","sent":false}],"promiseId":null,"on":true,"done":false,"#
            + #""repeat":{"words":"Every 2 weeks on Tue","regularId":"r1"}}}]}"#
        let (plants, reminders) = try await comingUp(days: made)
        let card = plants.reminderCard(made: reminders, today: "2026-12-30")
        #expect(card?.id == "m1")
        #expect(card?.isNotMade == false)
    }

    // One not made yet opens the repeat itself, all of it. Break: its friend, details or ping missing, so the next
    // change takes them off every date.
    @Test func aDateNotMadeYetOpensTheRepeat() async throws {
        let card = try await notMade()
        #expect(card.isNotMade)
        #expect([card.what, card.details, card.friendId] == ["Water the plants", "The fern too", "priya"])
        #expect([card.day, card.happensOn] == ["2027-01-05", "2027-01-05"])
        #expect(card.pings == [.init(day: "2027-01-04", time: "09:00")])
        #expect(card.repeats == "Every 2 weeks on Tue")
    }

    // One with its pings off shows none. Break: "Pings you the day before" for one that stays silent.
    @Test func oneThatStaysSilentShowsNoPing() async throws {
        let silent = Self.plants(remind: #"{"on":false,"pings":[{"daysBefore":1,"time":"09:00"}]}"#)
        #expect(try await comingUp(silent).0.reminderCard(made: [], today: "2026-12-22")?.pings == [])
    }

    // Up to 7 days ahead every date is made (rule 5), so one that isn't here was ticked a moment ago or isn't read yet:
    // its row waits. Break: tomorrow's opened as the repeat, with a day that can't be moved.
    @Test(arguments: [("2026-12-28", true), ("2026-12-29", false), ("2027-01-05", false)])
    func aDateWithin7DaysIsNeverTheRepeats(today: String, opens: Bool) async throws {
        #expect((try await comingUp().0.reminderCard(made: [], today: today) != nil) == opens)
    }

    // Saved, it goes to the repeat, for every date, with nothing else changed. Break: a change sent to a reminder that
    // isn't there, which the card would call deleted.
    @Test func aChangeGoesToEveryDate() async throws {
        let saved = FakeServer.Answer.json(.ok, #"{"regular":\#(Self.plants()),"dates":[]}"#)
        let (store, server) = await StopRepeatingTests.store(StopRepeatingTests.today([]), then: [saved])
        let card = try await notMade().forEditing
        let answer = await store.sendChange(
            card,
            to: ReminderDraft(
                what: "Water all the plants", details: card.details, friendId: card.friendId, happensOn: card.happensOn,
                pings: card.pings))
        guard case .saved = answer else { return #expect(Bool(false), "not saved: \(answer)") }
        #expect(server.changes == [#"PATCH /v1/regulars/r1 {"text":"Water all the plants"}"#])
    }
}

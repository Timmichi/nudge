import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// "Also promise it?" after a reminder that repeats (specs/008-stars-streak, "Reminders and things that repeat"). Which
/// words ask is `PromiseAskTests`. Wednesday Dec 30 2026; the first Sunday is Jan 3.
@MainActor struct RepeatAskTests {
    private static let wednesday = "2026-12-30"
    private static let sunday = "2027-01-03"

    private static func friend(_ name: String) -> FriendItem {
        FriendItem(
            id: "f1", name: name, firstName: name, middleName: nil, lastName: nil, contactId: nil, rhythmDays: nil,
            birthday: nil, pips: 0, onBreak: nil, status: "")
    }

    private static func asked(
        _ what: String, for name: String, words: String = "Every Sun", weekdays: [Int]? = [0], first: String = sunday
    ) -> RepeatAsk? {
        RepeatAsk(
            ReminderItem(
                id: "g1", friendId: "f1", what: what, details: "Ask about the garden", day: first,
                pings: [.init(day: first, time: "09:00")], repeats: words, regularId: "g1"),
            repeats: .init(every: weekdays == nil ? .day : .week, weekdays: weekdays, startsOn: first),
            friend: friend(name))
    }

    // The board's words. A first Sunday still to come earns Kept your word too; one that's today doesn't. Break: the
    // tray promising stars the first day doesn't pay, or hiding that it won't.
    @Test func itSaysWhatEveryDateEarns() throws {
        let mom = try #require(Self.asked("Call Mom", for: "Mom"))
        #expect(mom.saved == "Reminder saved: Call Mom, every Sunday")
        #expect(mom.promise == "Promise to call Mom every Sunday")
        #expect(
            mom.stakes(today: Self.wednesday)
                == "Kept Sundays earn 30 stars instead of 20. A missed one can put your flame out.")
        #expect(
            mom.stakes(today: Self.sunday)
                == "Kept Sundays earn 30 stars instead of 20, after the first day. A missed one can put your flame out."
        )
        // It starts on a Wednesday, but its first Sunday is still to come.
        let early = try #require(Self.asked("Call Mom", for: "Mom", first: Self.wednesday))
        #expect(!early.stakes(today: Self.wednesday).contains("first day"))
    }

    // Break: "Promise to coffee with Sam", "every Sunday every Sunday", or a call's stars on every kind.
    @Test(arguments: [
        ("Text Sam", "Every day", "Promise to text Sam every day", 20, 10),
        ("Coffee with Sam", "Every Tue", "Promise coffee with Sam every Tuesday", 50, 40),
        ("FaceTime Sam every Sunday", "Every Sun", "Promise to facetime Sam every Sunday", 30, 20),
        ("Pick up Sam's lunch", "Weekdays", "Promise to give Sam the lunch every weekday", 50, 40),
    ])
    func eachKindHasItsOwnWordsAndStars(what: String, words: String, promise: String, kept: Int, plain: Int) throws {
        let asked = try #require(Self.asked(what, for: "Sam", words: words))
        #expect(asked.promise == promise)
        #expect(asked.stakes(today: Self.wednesday).contains("\(kept) stars instead of \(plain)."))
    }

    // Break: a question on a reminder that isn't something you do with or for them, or on one with no friend.
    @Test func anythingElseAsksNothing() {
        #expect(Self.asked("Take vitamins", for: "Sam") == nil)
        let reminder = ReminderItem(
            id: "g1", friendId: nil, what: "Call Mom", details: "", day: Self.sunday, pings: [], repeats: "Every Sun",
            regularId: "g1")
        #expect(RepeatAsk(reminder, repeats: .init(every: .week, startsOn: Self.sunday), friend: nil) == nil)
    }

    private static let made = FakeServer.Answer.json(
        .created, #"{"regular":\#(ChangeRepeatingReminderTests.regular),"dates":[]}"#)
    private static let today = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2027-01-03","name":"Sun","bubbles":[],"#
            + #""friends":[],"done":0,"total":0}],"reminders":[{"id":"r1","friendId":"f1","what":"Call Mom","#
            + #""details":"","happensOn":null,"day":"2027-01-03","pings":[],"promiseId":null,"on":true,"done":false,"#
            + #""daysLate":null,"repeat":{"words":"Every Sun","regularId":"g1"}}]}"#)

    // Break: one Sunday promised, the promise without the reminder's ping or details, both left to nag about one call, or
    // iOS never asking to allow the promise's notifications (specs/012-reminders, decision 7).
    @Test func aYesPromisesEveryDateInPlaceOfTheReminder() async throws {
        let (store, server) = await StopRepeatingTests.store(
            Self.today, then: [Self.made, StopRepeatingTests.stopped])
        server.today = Self.today
        var asksForNotifications = false
        store.askToNotify = { asksForNotifications = true }
        await store.promiseEvery(try #require(Self.asked("Call Mom", for: "Mom")))
        #expect(asksForNotifications)
        #expect(
            server.changes == [
                #"POST /v1/regulars {"countsAs":"call","details":"Ask about the garden","friendIds":["f1"],"#
                    + #""makes":"promise","remind":{"on":true,"pings":[{"daysBefore":0,"time":"09:00"}]},"#
                    + #""repeat":{"every":"week","startsOn":"2027-01-03","weekdays":[0]},"text":"Call Mom"}"#,
                "POST /v1/regulars/g1/end {}",
            ])
        #expect(store.pill?.kind == .note("Promised", detail: "Call Mom, every Sunday", sentence: true))
    }

    // Getting something is an errand of its own: its reminder stays (specs/012-reminders). Break: the errand deleted, or
    // two pings for it.
    @Test func anErrandsReminderStays() async throws {
        let (store, server) = await StopRepeatingTests.store(Self.today, then: [Self.made, Self.today])
        await store.promiseEvery(try #require(Self.asked("Pick up Mom's lunch", for: "Mom")))
        #expect(server.changes.count == 1)
        #expect(server.changes.first?.contains(#""remind":{"on":false}"#) == true)
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // The promise is made and the connection drops before the reminder has gone. Break: "Couldn't save" about a promise
    // that was made, or a second promise for every Sunday.
    @Test func aDroppedConnectionSendsOnlyTheEndingAgain() async throws {
        let (store, server) = await StopRepeatingTests.store(
            Self.today, then: [Self.made, .offline, StopRepeatingTests.stopped])
        server.today = Self.today
        await store.promiseEvery(try #require(Self.asked("Call Mom", for: "Mom")))
        #expect(server.requests.filter { $0.path == "/v1/regulars" }.count == 1)
        #expect(server.changes.suffix(2) == ["POST /v1/regulars/g1/end {}", "POST /v1/regulars/g1/end {}"])
        #expect(store.pill?.kind == .note("Promised", detail: "Call Mom, every Sunday", sentence: true))
    }
}

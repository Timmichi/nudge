import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The question after a new reminder (Tim, 2026-12-22): when it's asked, what each answer sends, and what's left when an
/// answer can't be saved. Which words ask what is `PromiseAskTests`.
@MainActor struct PromiseQuestionTests {
    private static let sam = FriendItem(
        id: "sam", name: "Sam", firstName: "Sam", middleName: nil, lastName: "Kim", contactId: nil, rhythmDays: nil,
        birthday: nil, pips: 0, onBreak: nil, status: "")
    /// Today and tomorrow, empty, with "Call Sam" in the tray.
    private static let today = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":["#
            + #"{"date":"2026-12-22","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0},"#
            + #"{"date":"2026-12-23","name":"Wed","bubbles":[],"friends":[],"done":0,"total":0}],"#
            + #""reminders":[{"id":"r1","friendId":"sam","what":"Call Sam","details":"","happensOn":null,"#
            + #""day":"2026-12-22","pings":[],"promiseId":null,"on":true,"done":false,"daysLate":null}]}"#)
    private static let made = FakeServer.Answer.json(
        .created,
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Call Sam","details":"","countsAs":"call","stars":20,"#
            + #""day":"2026-12-22","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-22","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]}"#)

    private func reminder(_ what: String, pings: [ReminderItem.Ping] = []) -> ReminderItem {
        ReminderItem(
            id: "r1", friendId: "sam", what: what, details: "", happensOn: nil, day: "2026-12-22", pings: pings)
    }

    /// Today, just asked about `what`, then answering with `answers`.
    private func asked(_ what: String, then answers: [FakeServer.Answer] = []) async -> (TodayStore, FakeServer) {
        let transport = FakeServer([Self.today] + answers)
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }),
            clock: ManualClock(), retryPause: .zero)
        await store.load()
        store.askToPromise(reminder(what), friend: Self.sam)
        return (store, transport)
    }

    private func sent(_ transport: FakeServer) throws -> [String: AnyHashable] {
        let at = try #require(transport.requests.firstIndex { $0.method == .post })
        #expect(transport.requests[at].path == "/v1/bubbles")
        return try #require(
            try JSONSerialization.jsonObject(with: Data(transport.bodies[at].utf8)) as? [String: AnyHashable])
    }

    // "A Text 10 or a Call 20 ... kept your word is always 10": a call for today is 20, for a later day 30, and giving is
    // 40. Break: the old 40 and 80 on the waiting bubble, or tomorrow's promise losing its 10.
    @Test func theWaitingBubbleShowsWhatThePromiseWillEarn() throws {
        var call = try #require(PromiseQuestion(reminder("Call Sam"), friend: Self.sam))
        #expect(call.item(today: "2026-12-22").stars == 20)
        #expect(call.item(today: "2026-12-21").stars == 30)
        call.day = "2026-12-22"
        #expect(call.item(today: "2026-12-22").stars == 20)
        var give = try #require(PromiseQuestion(reminder("Pick up Sam's jersey"), friend: Self.sam))
        #expect(give.item(today: "2026-12-22").stars == 40)
        give.day = "2026-12-23"
        #expect(give.item(today: "2026-12-22").stars == 50)
    }

    // Break: "also" deleting the reminder, a promise for the wrong day or friend, the pill naming another day, or iOS
    // never asking to allow the promise's notifications (specs/012-reminders, decision 7).
    @Test func alsoMakesThePromiseAndKeepsTheReminder() async throws {
        let (store, transport) = await asked("Pick up Sam's jersey", then: [Self.made, Self.today])
        var asksForNotifications = false
        store.askToNotify = { asksForNotifications = true }
        let id = try #require(store.question?.id)
        Task { await store.promiseAsked(on: "2026-12-23") }
        #expect(await eventually { store.pill != nil })
        #expect(await eventually { asksForNotifications })
        let body = try sent(transport)
        #expect(body["id"] as? String == id)
        #expect(body["text"] as? String == "Give Sam the jersey")
        #expect(body["day"] as? String == "2026-12-23")
        #expect(body["friendIds"] as? [String] == ["sam"])
        #expect(body["fromReminderId"] == nil)
        #expect(store.pill?.kind == .note("Promised for tomorrow", detail: nil))
        #expect(store.isSentAway(id), "It should float into tomorrow")
        #expect(await eventually { store.question == nil })
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // Break: "instead" sent as two calls (which can leave both, or neither), or Undo leaving the reminder deleted.
    @Test func insteadReplacesTheReminderInOneCallAndUndoTakesItBack() async throws {
        let (store, transport) = await asked(
            "Call Sam", then: [Self.made, Self.today, .json(.ok, #"{"reminder":null}"#), Self.today])
        let id = try #require(store.question?.id)
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { store.pill != nil && store.question == nil })
        #expect(try sent(transport)["fromReminderId"] as? String == "r1")
        #expect(store.pill?.kind == .note("Promised for today", detail: nil))
        await store.undo(try #require(store.pill?.undo))
        #expect(transport.requests.contains { $0.path == "/v1/bubbles/\(id)/take-back" })
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // Break: the ping you set lost with the reminder, or one that already went sent again.
    @Test func insteadKeepsThePingsStillToCome() throws {
        let gone = ReminderItem.Ping(day: "2020-01-01", time: "09:00")
        let sent = ReminderItem.Ping(day: "2099-01-01", time: "09:00", sent: true)
        let toCome = ReminderItem.Ping(day: "2099-01-02", time: "17:00")
        let some = try #require(PromiseQuestion(reminder("Call Sam", pings: [gone, sent, toCome]), friend: Self.sam))
        #expect(some.pings(after: .now) == .pings([toCome]))
        let none = try #require(PromiseQuestion(reminder("Call Sam", pings: [gone]), friend: Self.sam))
        #expect(none.pings(after: .now) == nil)
    }

    // Break: the reminder gone, or the faint bubble or its card left behind, when the promise can't be saved; Try again
    // making a second promise under a new id; or iOS asking to allow notifications before it's saved, or not once it is.
    @Test func notSavedLeavesTheReminderAndTryAgainSendsTheSamePromise() async throws {
        let (store, transport) = await asked(
            "Call Sam", then: [.offline, .offline, .offline, Self.made, Self.today])
        var asksForNotifications = false
        store.askToNotify = { asksForNotifications = true }
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { store.pill?.kind == .couldntSave && store.question == nil })
        #expect(store.board?.reminders.map(\.id) == ["r1"])
        #expect(!asksForNotifications)
        await store.tryAgain()
        #expect(asksForNotifications)
        let posts = zip(transport.requests, transport.bodies).filter { $0.0.method == .post }.map(\.1)
        let ids = try posts.map {
            try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: AnyHashable])["id"]
        }
        #expect(ids.count == 4 && Set(ids).count == 1)
        #expect(store.pill?.kind == .note("Promised for today", detail: nil))
    }

    // Promise it didn't save, then you changed the reminder. Break: Try again promising the old words and deleting the
    // reminder you had changed.
    @Test func changingTheReminderEndsTryAgain() async throws {
        let (store, transport) = await asked("Call Sam", then: [.offline, .offline, .offline, Self.today])
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { store.pill?.kind == .couldntSave && store.question == nil })
        await store.reminderSaved(reminder("Call Sam about Friday"), changed: true)
        #expect(store.pill?.kind == .note("Reminder changed", detail: "Call Sam about Friday"))
        await store.tryAgain()
        #expect(transport.requests.filter { $0.method == .post }.count == 3)
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // The same from the tray with no connection, where the new words wait on this phone. Break: Try again still promising
    // the old words.
    @Test func changingTheWordsInTheTrayEndsTryAgainToo() async throws {
        let (store, transport) = await asked(
            "Call Sam", then: Array(repeating: .offline, count: 9))
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { store.pill?.kind == .couldntSave && store.question == nil })
        await store.changeWords(reminder("Call Sam"), from: "Call Sam", to: "Call Sam about Friday")
        #expect(store.pill?.kind != .couldntSave)
        await store.tryAgain()
        #expect(transport.requests.filter { $0.method == .post }.count == 3)
    }

    // From /code-review: the server refuses the card's change, so the reminder still has the words the promise is made
    // from. Break: Try again no longer making the promise.
    @Test func aCardsChangeThatIsNotSavedLeavesThePromiseToTryAgain() async throws {
        let (store, transport) = await asked(
            "Call Sam",
            then: Array(repeating: .offline, count: 3) + [.json(.badRequest, #"{"error":"bad_request"}"#)]
                + Array(repeating: .offline, count: 3))
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { store.pill?.kind == .couldntSave && store.question == nil })
        let words = ReminderDraft(what: "Call Sam about Friday", friendId: "sam", happensOn: nil, pings: [])
        guard case .refused = await store.sendChange(reminder("Call Sam"), to: words) else {
            Issue.record("the change wasn't refused")
            return
        }
        #expect(store.pill?.kind == .couldntSave)
        await store.tryAgain()
        #expect(transport.requests.filter { $0.method == .post }.count == 6)
    }

    // Try again is sending something else first when you change the reminder. Break: the promise still going out after it,
    // from the old words.
    @Test func changingTheReminderWhileTryAgainIsSendingEndsItToo() async throws {
        let first = FakeServer.Held(.json(.internalServerError, "{}"))
        let (store, transport) = await asked("Call Sam", then: Array(repeating: .offline, count: 6) + [.held(first)])
        // One that repeats needs a connection, so its words wait for Try again.
        let other = ReminderItem(
            id: "r2", friendId: nil, what: "Water plants", details: "", happensOn: nil, day: "2026-12-22", pings: [],
            regularId: "w1")
        await store.changeWords(other, from: "Water plants", to: "Water the plants")
        Task { await store.promiseAsked(on: "2026-12-22") }
        #expect(await eventually { transport.requests.count == 7 && store.question == nil })
        let sending = Task { await store.tryAgain() }
        await first.sent()
        store.dropStale(of: "r1")
        first.release()
        await sending.value
        #expect(transport.requests.filter { $0.method == .post }.count == 3)
    }

    // Break: the question following you to another sheet, or its own day picker ending it.
    @Test func movingOnEndsItAndPickingADayDoesnt() async throws {
        let (store, _) = await asked("Pick up Sam's jersey")
        let question = try #require(store.question)
        store.sheet = .askedDay(question)
        store.sheet = nil
        #expect(store.question == question)
        store.newPromise(onToday: true)
        #expect(store.question == nil)
    }

    // Break: a question with no friend, or over a tab where its bubble has no place.
    @Test func onlyAboutAFriendAndOnlyOnToday() async throws {
        let (store, _) = await asked("Water the plants")
        #expect(store.question == nil)
        store.askToPromise(reminder("Call Sam"), friend: nil)
        #expect(store.question == nil)
        store.shownDay = "2026-12-25"
        store.askToPromise(reminder("Call Sam"), friend: Self.sam)
        #expect(store.question == nil)
        store.shownDay = nil
        store.tab = .friends
        store.askToPromise(reminder("Call Sam"), friend: Self.sam)
        #expect(store.question == nil)
    }
}

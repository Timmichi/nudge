import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// What you do to a reminder with no connection (specs/020-offline, "Saving"): it shows at once, is kept on the phone and
/// is sent later.
@MainActor struct WaitingRemindersTests {
    private let server = FakeServer([])
    private let waiting = UnsentList<WaitingChange>(
        key: "changes-ana", defaults: UserDefaults(suiteName: "waiting-\(UUID().uuidString)")!)

    private var api: Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
    }

    private static let today = NudgeDay.of(.now)
    /// For Remind me, which pings an hour from now: from 2 to 3 AM that's the next Nudge day, so not in today's tray.
    private static let noon = ReminderWords.moment(.init(day: today, time: "12:00"))!

    private static func reminder(friend: Bool = false, day: String? = today, done: Bool = false) -> String {
        #"{"id":"r1","friendId":\#(friend ? #""mom""# : "null"),"what":"Call Mom","details":"","happensOn":null,"#
            + #""day":\#(day.map { #""\#($0)""# } ?? "null"),"pings":[],"promiseId":null,"on":true,"#
            + #""done":\#(done),"daysLate":null}"#
    }

    /// Today with 100 stars and these reminders in the tray.
    private static func today(_ reminders: String...) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(today)","name":"Tue","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"stars":{"total":100,"week":0,"weekLimit":400},"streak":null,"#
                + #""reminders":[\#(reminders.joined(separator: ","))]}"#)
    }

    /// The app opened on one reminder, with no connection from here on but for reading Today.
    private func opened(friend: Bool = false, clock: ManualClock = ManualClock()) async throws -> (
        TodayStore, ReminderItem
    ) {
        server.today = Self.today(Self.reminder(friend: friend))
        let store = TodayStore(api: api, clock: clock, retryPause: .zero, waiting: waiting)
        await store.load()
        return (store, try #require(store.board?.reminders.first))
    }

    private func sent(to path: String) -> [[String: AnyHashable]] {
        zip(server.requests, server.bodies).compactMap { request, body in
            guard request.path == path else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: AnyHashable]
        }
    }

    // Ticked with no connection: it's under Done with its Undo, and stays there on a Today read before the server has it.
    // It's sent as the same tick until it's answered. Break: "Couldn't save", the row back to do, or a new tick each time.
    @Test func aTickWithNoConnectionStaysDone() async throws {
        let (store, row) = try await opened()
        await store.markDone(row)
        #expect(store.board?.reminders.map(\.done) == [true])
        #expect(store.pill?.kind == .note("Done", detail: "Call Mom") && store.pill?.undo != nil)
        await store.load()
        #expect(store.board?.reminders.map(\.done) == [true])

        server.then(.json(.ok, Self.reminder(done: true)), for: "/v1/reminders/r1/done")
        server.today = Self.today(Self.reminder(done: true))
        await store.load()
        #expect(waiting.all.isEmpty)
        #expect(store.board?.reminders.map(\.done) == [true])
        #expect(Set(sent(to: "/v1/reminders/r1/done").map { $0["actionId"] }).count == 1)
    }

    // The connection comes back and Today is read while a send that began without one is still out: once that fails, the
    // tick is sent again. Break: the read joining a send that gives up, so the server has the tick only at the next read.
    @Test func aReadDuringASendWithNoConnectionSendsItAgain() async throws {
        let clock = ManualClock()
        let (store, row) = try await opened(clock: clock)
        await store.markDone(row)
        let lost = FakeServer.Held(.offline)
        server.then(.held(lost), for: "/v1/reminders/r1/done")
        let sending = Task { await store.sendWaiting() }
        await lost.sent()
        server.then(.json(.ok, Self.reminder(done: true)), for: "/v1/reminders/r1/done")
        let reading = Task { await store.load() }
        // The read waits for that send, for up to 5 s.
        await clock.waitForSleepers(dueWithin: .seconds(5))
        lost.release()
        _ = await (sending.value, reading.value)
        #expect(waiting.all.isEmpty)
    }

    // Undo of a tick that went out meanwhile is the reminder's own. Break: a bubble's Undo sent for it, which the server
    // has no bubble for.
    @Test func undoAfterItsSentIsTheRemindersOwn() async throws {
        let (store, row) = try await opened()
        await store.markDone(row)
        server.then(.json(.ok, Self.reminder(done: true)), for: "/v1/reminders/r1/done")
        server.today = Self.today(Self.reminder(done: true))
        await store.load()
        server.then(.json(.ok, Self.reminder()), for: "/v1/reminders/r1/undo")
        server.today = Self.today(Self.reminder())
        await store.undo(try #require(store.pill?.undo))
        #expect(store.board?.reminders.map(\.done) == [false])
        #expect(
            sent(to: "/v1/reminders/r1/undo").map { $0["actionId"] }
                == [sent(to: "/v1/reminders/r1/done").last?["actionId"]])
    }

    // Deleted with no connection: gone, and Undo brings it back with nothing left to send. Break: the row sliding back as
    // if it failed, or a delete that goes out after its Undo.
    @Test func aDeleteWithNoConnectionCanBeUndone() async throws {
        let (store, row) = try await opened()
        let deleted = await store.delete(row)
        #expect(deleted)
        #expect(store.board?.reminders.isEmpty == true)
        #expect(store.pill?.kind == .note("Deleted", detail: TodayStore.Pill.deletedTo, sentence: true))
        await store.undo(try #require(store.pill?.undo))
        #expect(store.board?.reminders.map(\.id) == ["r1"])
        let left = waiting.all.filter { !$0.undone }
        #expect(left.isEmpty)
    }

    // New day with no connection: off Today and on that day on Coming up, sent with when you tapped. Break: on neither, or
    // still on the day it left.
    @Test func aNewDayWithNoConnectionIsOnComingUp() async throws {
        let (store, row) = try await opened()
        let tomorrow = LocalDay.adding(1, to: Self.today)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(
            .json(.ok, #"{"days":[],"months":[],"noDayYet":[\#(Self.reminder(day: nil))],"repeating":[]}"#),
            for: "/v1/coming-up")
        await comingUp.load()
        await store.newDay(row, .tomorrow)
        #expect(store.board?.reminders.isEmpty == true)
        guard case .loaded(let days, _) = comingUp.state else { return #expect(Bool(false), "Coming up isn't read") }
        #expect(days.map(\.date) == [tomorrow] && days.flatMap(\.reminders).map(\.id) == ["r1"])
        #expect(comingUp.noDayYet.isEmpty)
        let body = try #require(sent(to: "/v1/reminders/r1/new-day").first)
        #expect(body["day"] as? String == tomorrow && body["madeAt"] != nil)
    }

    // No day yet with no connection keeps it in the tray, below the line. Break: gone from Today, or still on today.
    @Test func noDayYetWithNoConnectionStaysInTheTray() async throws {
        let (store, row) = try await opened()
        await store.newDay(row, .noDayYet)
        #expect(store.board?.reminders.map(\.id) == ["r1"])
        #expect(store.board?.reminders.map(\.day) == [nil])
        #expect(store.pill?.kind == .note("Moved to No day yet", detail: "Call Mom"))
    }

    // Swiped back while the tick from before is being sent: the server gets the tick first, so the last swipe wins.
    // Break: both sent at once, which can leave it done.
    @Test func aSwipeBackGoesAfterATickBeingSent() async throws {
        let (store, row) = try await opened()
        await store.markDone(row)
        let slow = FakeServer.Held(.json(.ok, Self.reminder(done: true)))
        server.then(.held(slow), for: "/v1/reminders/r1/done")
        server.then(.json(.ok, Self.reminder()), for: "/v1/reminders/r1/not-done")
        let sending = Task { await store.sendWaiting() }
        await slow.sent()
        let back = Task { await store.notDone(row) }
        #expect(await eventually { store.board?.reminders.map(\.done) == [false] })
        #expect(waiting.all.map(\.what) == [.tick(true), .tick(false)])
        for _ in 0..<50 { await Task.yield() }
        #expect(!server.requests.contains { $0.path == "/v1/reminders/r1/not-done" })
        slow.release()
        _ = await (sending.value, back.value)
        #expect(server.requests.contains { $0.path == "/v1/reminders/r1/not-done" } && waiting.all.isEmpty)
    }

    // Ticked and swiped back with no connection, one with no day is still on Coming up. Break: gone from No day yet until
    // both are sent.
    @Test func aSwipeBackPutsItBackUnderNoDayYet() async throws {
        let (store, row) = try await opened()
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(
            .json(.ok, #"{"days":[],"months":[],"noDayYet":[\#(Self.reminder(day: nil))],"repeating":[]}"#),
            for: "/v1/coming-up")
        await comingUp.load()
        await store.markDone(row)
        #expect(comingUp.noDayYet.isEmpty)
        await store.notDone(row)
        #expect(comingUp.noDayYet.map(\.id) == ["r1"])
    }

    // Undo of Remind me takes what you changed on it since too. Break: the reminder still in the tray after Undo, then
    // "Couldn't save" for one you undid.
    @Test func undoOfRemindMeTakesItsChangesToo() async throws {
        let (store, _) = try await opened()
        await store.remindMe(friendId: nil, what: "Basketball", now: Self.noon)
        let undo = try #require(store.pill?.undo)
        let made = try #require(store.board?.reminders.last)
        #expect(await store.changeWords(made, from: "Basketball", to: "Tennis"))
        #expect(store.board?.reminders.map(\.what) == ["Call Mom", "Tennis"])
        await store.undo(undo)
        #expect(store.board?.reminders.map(\.what) == ["Call Mom"] && waiting.all.isEmpty)
    }

    // The same while Remind me is being sent, so its change waits for that. Break: the change sent for a reminder that's
    // gone, then "Couldn't save" for one you undid.
    @Test func undoOfRemindMeBeingSentTakesItsChangesToo() async throws {
        let (store, _) = try await opened()
        await store.remindMe(friendId: nil, what: "Basketball", now: Self.noon)
        let undo = try #require(store.pill?.undo)
        let made = try #require(store.board?.reminders.last)
        let slow = FakeServer.Held(.json(.created, Self.reminder()))
        server.then(.held(slow), for: "/v1/reminders")
        let sending = Task { await store.sendWaiting() }
        await slow.sent()
        let change = Task { await store.changeWords(made, from: "Basketball", to: "Tennis") }
        #expect(await eventually { waiting.all.count == 2 })
        let undoing = Task { await store.undo(undo) }
        #expect(await eventually { waiting.all.first?.undone == true })
        // Into Recently deleted, then gone from there.
        server.answers = [.json(.noContent, ""), .json(.noContent, "")]
        slow.release()
        _ = await (sending.value, change.value, undoing.value)
        #expect(!server.requests.contains { $0.method == .patch })
        #expect(waiting.all.isEmpty && store.refused.all.isEmpty)
    }

    // Ticked and counted with no connection: asked right away, the stars go up, and both are sent later, the catch-up for
    // when you said so. Break: the question only once it's saved, or the catch-up lost.
    @Test func countingATickWithNoConnectionWaits() async throws {
        let (store, row) = try await opened(friend: true)
        await store.markDone(row)
        guard case .count(let asked)? = store.sheet else { return #expect(Bool(false), "Nothing was asked") }
        let mom = FriendItem(
            id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: 7,
            birthday: nil, pips: 0, onBreak: nil, status: "")
        await store.countCatchUp(asked, with: mom, as: .call)
        #expect(store.starTotal == 100 + CountsAs.call.stars)
        #expect(waiting.all.count == 2)
        let body = try #require(sent(to: "/v1/friends/mom/caught-up").first)
        #expect(body["id"] as? String == asked.id && body["madeAt"] != nil)
    }

    // New words with no connection show at once and wait behind a tick from before, so the server gets both in order.
    // Break: the words back as they were, or saved on the server while the tick before them is still here.
    @Test func newWordsWaitBehindATick() async throws {
        let (store, row) = try await opened()
        await store.markDone(row)
        server.then(.json(.ok, Self.reminder()), for: "/v1/reminders/r1")
        let changed = await store.changeWords(row, from: "Call Mom", to: "Call Dad")
        #expect(changed && store.board?.reminders.map(\.what) == ["Call Dad"])
        #expect(sent(to: "/v1/reminders/r1").isEmpty)

        server.then(.json(.ok, Self.reminder(done: true)), for: "/v1/reminders/r1/done")
        await store.load()
        #expect(waiting.all.isEmpty)
        let body = try #require(sent(to: "/v1/reminders/r1").first)
        #expect(body["what"] as? String == "Call Dad" && body["madeAt"] != nil && body["pings"] == nil)
    }

    // Moved from its row with no connection, though an early ping has rung: off Today, on its new day on Coming up, and
    // Undo puts it back with nothing left to send. Break: "Couldn't save", or the row kept in the tray by the old ping.
    @Test func aMoveFromItsRowWithNoConnectionLeavesTheTray() async throws {
        let (store, plain) = try await opened()
        var row = plain
        row.pings = [.init(day: LocalDay.adding(-1, to: Self.today), time: "09:00", sent: true)]
        let friday = LocalDay.adding(3, to: Self.today)
        let moved = await store.changeInRow(row, pill: (title: "Moved", detail: nil)) { $0.happensOn = friday }
        // Its first WHEN IT HAPPENS isn't a move, so it stays.
        #expect(moved && store.board?.reminders.map(\.happensOn) == [friday])
        await store.undo(try #require(store.pill?.undo))

        row.happensOn = Self.today
        await store.changeInRow(row, pill: (title: "Moved", detail: nil)) { $0.happensOn = friday }
        #expect(store.board?.reminders.isEmpty == true)
        #expect(store.pill?.kind == .note("Moved", detail: "Call Mom"))
        await store.undo(try #require(store.pill?.undo))
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // Changed on its card with no connection: it counts as saved, so the card closes, and shows the change. Break: the
    // card held open on "Couldn't save · Try again".
    @Test func aCardsChangeWithNoConnectionIsKept() async throws {
        let (store, row) = try await opened()
        var words = ReminderDraft(row)
        words.details = "About Friday"
        guard case .saved(let kept) = await store.sendChange(row, to: words) else {
            Issue.record("The card stays open")
            return
        }
        #expect(kept.details == "About Friday" && store.board?.reminders.map(\.details) == ["About Friday"])
        #expect(waiting.all.count == 1)
    }

    // Made on its card with no connection: in the tray for today, on Coming up for a later day, and sent once there's an
    // answer, with the same id each time and when you made it. Break: the card held open on "Couldn't save · Try again",
    // two reminders on the server, or one that reaches the server the next day saved for that day.
    @Test(arguments: [0, 2]) func aReminderMadeWithNoConnectionIsKept(daysAhead: Int) async throws {
        let (store, _) = try await opened()
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(.json(.ok, #"{"days":[],"months":[],"noDayYet":[],"repeating":[]}"#), for: "/v1/coming-up")
        await comingUp.load()
        let day = LocalDay.adding(daysAhead, to: Self.today)
        let fields = ReminderDraft(what: " Buy milk ", details: "", happensOn: day, pings: [])
        let actionId = UUID().uuidString
        guard case .saved(let made) = await store.makeReminder(fields, actionId: actionId) else {
            Issue.record("The card stays open")
            return
        }
        #expect(made.what == "Buy milk")
        #expect(store.board?.reminders.map(\.id) == (daysAhead == 0 ? ["r1", made.id] : ["r1"]))
        if daysAhead > 0 {
            guard case .loaded(let days, _) = comingUp.state else {
                return #expect(Bool(false), "Coming up isn't read")
            }
            #expect(days.map(\.date) == [day] && days.flatMap(\.reminders).map(\.id) == [made.id])
        }
        await store.load()
        let bodies = sent(to: "/v1/reminders")
        #expect(bodies.count > 1 && Set(bodies.map { $0["id"] }) == [made.id])
        #expect(Set(bodies.map { $0["madeAt"] }).count == 1 && bodies.first?["madeAt"] != nil)
        #expect(Set(bodies.map { $0["actionId"] }) == [actionId])
    }

    // Remind me with no connection: in the tray, with when it pings on the pill, and that ping is what's sent later, since
    // the server's default would count from when it arrives. Undo takes it off the list. Break: "Couldn't save", or a ping
    // that isn't the one the pill said.
    @Test func remindMeWithNoConnectionKeepsItsPing() async throws {
        let (store, _) = try await opened()
        await store.remindMe(friendId: nil, what: "Basketball", now: Self.noon)
        let made = try #require(store.board?.reminders.last)
        let ping = try #require(made.pings.first)
        #expect(made.what == "Basketball")
        #expect(
            store.pill?.kind == .note("Reminder at \(PromiseItem.clock(ping.time))", detail: "Basketball"))
        await store.load()
        let later = try #require(sent(to: "/v1/reminders").last)
        #expect(later["pings"] == [["day": ping.day, "time": ping.time]] as [[String: String]] as AnyHashable)

        await store.undo(try #require(store.pill?.undo))
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }
}

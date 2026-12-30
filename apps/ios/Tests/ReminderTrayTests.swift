import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// Today's reminders tray (specs/012-reminders, spec 4 and 5, "Smaller rules"): what a row says, ticking (and "Keep
/// your reminder for…?"), "Still need it?" and Undo, against a fake server. Monday Dec 14 2026.
@MainActor struct ReminderTrayTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()
    private let toThursday: (title: String, detail: String?) = ("Moved to Thu, Dec 17", nil)

    // Spec "Smaller rules": This weekend is the coming Saturday (on a Saturday or Sunday, the next one); Next week is
    // next Monday. Break: This weekend on a Saturday giving today, or Next week on a Sunday skipping tomorrow's Monday.
    @Test func newDaysDates() {
        #expect(ReminderNewDay.tomorrow.day(from: "2026-12-14") == "2026-12-15")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-14") == "2026-12-19")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-14") == "2026-12-21")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-19") == "2026-12-26")
        #expect(ReminderNewDay.thisWeekend.day(from: "2026-12-20") == "2026-12-26")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-20") == "2026-12-21")
        #expect(ReminderNewDay.nextWeek.day(from: "2026-12-19") == "2026-12-21")
        #expect(ReminderNewDay.noDayYet.day(from: "2026-12-14") == nil)
    }

    // Spec 012, item 4 (Tim, 2026-12-23): when it's due, then its ping. Worked examples from the spec. Break: the due
    // day left out, a ping on a reminder that never pings, or one gone by read as still to come.
    @Test func aRowsQuietLine() throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let line = { (r: ReminderItem) in ReminderWords.rowLine(r, today: "2026-12-14", now: tenAM) }
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        #expect(line(gym) == ("For today", "Pings 6 PM"))
        let card = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00")])
        #expect(line(card) == ("For Sun", "Pinged 9 AM"))
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00"), ("2026-12-18", "09:00")])
        #expect(line(photos) == ("For Sun", "Pings Fri 9 AM"))
        // Tim, 2026-12-25: a ping's day is the day on the clock, on Monday morning and at 1 AM on Tuesday, when today is
        // still Monday. Break: Tuesday's 1 AM named for Monday, "Pings 1 AM".
        let bins = reminder(day: "2026-12-14", pings: [("2026-12-14", "09:00"), ("2026-12-15", "02:00")])
        #expect(line(bins) == ("For today", "Pings Tue 2 AM"))
        let oneAM = try #require(ReminderWords.moment(.init(day: "2026-12-15", time: "01:00")))
        #expect(ReminderWords.rowLine(bins, today: "2026-12-14", now: oneAM) == ("For today", "Pings Tue 2 AM"))
        let gift = reminder(day: "2026-12-28", pings: [("2026-12-21", "09:00")])
        #expect(line(gift) == ("For Dec 28", "Pings Dec 21 9 AM"))
        let plants = reminder(day: "2026-12-14", pings: [])
        #expect(line(plants) == ("For today", nil))
        // Tim, 2026-12-22: one with no day is in the tray every day, its grey line saying so.
        #expect(line(reminder(day: nil, pings: [])) == ("No day yet", nil))
        // Its ping rang, then its day was taken off. Break: "No day yet · Pinged 9 AM".
        #expect(line(reminder(day: nil, pings: [("2026-12-14", "09:00")])) == ("No day yet", nil))
        // Ticked at 10 AM: its 6 PM ping won't come. Break: "Pings 6 PM" under Done.
        var ticked = gym
        ticked.done = true
        #expect(line(ticked) == ("For today", nil))
    }

    // Spec 012, item 4 (Tim, 2026-12-23): a day gone by says so, by its weekday for 6 days back and its date before
    // that. Break: "For Sun" on one that was due yesterday, "yesterday" for the day before, or a weekday 7 days on.
    @Test func aRowWhoseDayHasGoneBySaysWasDue() throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let line = { (r: ReminderItem) in ReminderWords.rowLine(r, today: "2026-12-14", now: tenAM) }
        // Dec 14, 2026 is a Monday.
        let book = reminder(day: "2026-12-13", pings: [("2026-12-13", "17:00")])
        #expect(line(book) == ("Was for Sun", "Pinged Sun 5 PM"))
        #expect(line(reminder(day: "2026-12-08", pings: [])) == ("Was for Tue", nil))
        #expect(line(reminder(day: "2026-12-07", pings: [])) == ("Was for Dec 7", nil))
        #expect(line(reminder(day: "2025-11-12", pings: [])) == ("Was for Nov 12", nil))
        // Ticked, it's no longer late, and its ping is behind it. Break: "For Sun · Pinged Sun 5 PM" under Done.
        var ticked = book
        ticked.done = true
        #expect(line(ticked) == ("For Sun", nil))
    }

    // Spec 012, item 4: a name with no room in the line goes, and VoiceOver still reads it and can change it. Break: who
    // it's for left out of what VoiceOver reads, or its action.
    @Test func aNameWithNoRoomIsStillRead() async throws {
        let (due, ping) = ("Was for Nov 12", "Pinged Nov 12 11:30 PM")
        let row = ReminderRow(
            what: "Send the photos", due: due, ping: ping, who: "Sam", person: nil, tick: {}, open: { _ in })
        try await VoiceOver.onScreen(row.frame(width: 600)) { _ = try await VoiceOver.find("Sam", in: $0) }
        try await VoiceOver.onScreen(row.frame(width: 240)) {
            let time = try await VoiceOver.find("\(due), \(ping), Sam", in: $0)
            #expect(time.accessibilityCustomActions?.map(\.name) == ["Change who it's for"])
        }
    }

    // Spec 4: ticking one with a ping still to come asks "It still pings you Fri at 9 AM" and sends nothing; Keep the ping
    // leaves it as it is. Break: the tick marking it done at once, so Friday's ping never comes.
    @Test func tickingWithAPingToComeAsksFirst() async throws {
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00"), ("2026-12-18", "09:00")])
        let (store, server) = await store(with: [photos], then: [])
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        #expect(store.asksFirst(photos, now: tenAM))
        guard case .keepReminder(_, let ping) = store.sheet else {
            Issue.record("no question")
            return
        }
        #expect(KeepReminderSheet.words(ping, today: "2026-12-14") == "Fri 9 AM")
        #expect(server.requests.count == 1)
    }

    // The question names a ping as the tray's row does, by the day on the clock (Tim, 2026-12-25). Break: Tuesday's 1 AM
    // named for Monday, "1 AM", or called "tomorrow", which is wrong at 12:30 AM on Tuesday.
    @Test func theQuestionNamesAPingAfterMidnightAsTheRowDoes() {
        let late = ReminderItem.Ping(day: "2026-12-15", time: "01:00")
        #expect(KeepReminderSheet.words(late, today: "2026-12-14") == "Tue 1 AM")
        #expect(KeepReminderSheet.words(.init(day: "2026-12-19", time: "01:00"), today: "2026-12-14") == "Sat 1 AM")
        #expect(
            KeepReminderSheet.words(.init(day: "2026-12-15", time: "09:00"), today: "2026-12-14") == "tomorrow at 9 AM")
    }

    // The sheet's title says why it came up: "It still pings you …", with the time as the tray's row has it. Worked
    // examples from the spec (Tim, 2026-12-22): today, tomorrow, within the week, beyond, and 1 AM by the day on the clock
    // (Tim, 2026-12-25). Break: a day word dropped or "at" missing, or a ping after midnight named for the day before.
    @Test func theTitleSaysWhenItPings() {
        let today = "2026-12-14"
        func when(_ day: String, _ time: String) -> String {
            KeepReminderSheet.when(.init(day: day, time: time), today: today)
        }
        #expect(when("2026-12-14", "18:00") == "at 6 PM")
        #expect(when("2026-12-15", "09:00") == "tomorrow at 9 AM")
        #expect(when("2026-12-19", "09:00") == "Sat at 9 AM")
        #expect(when("2026-12-28", "09:00") == "Mon Dec 28 at 9 AM")
        // Never "tomorrow at 1 AM": at 12:30 AM on Tuesday today is still Monday, and it's half an hour away.
        #expect(when("2026-12-15", "01:00") == "Tue at 1 AM")
        #expect(when("2026-12-19", "01:00") == "Sat at 1 AM")
        #expect(when("2026-12-29", "01:00") == "Tue Dec 29 at 1 AM")
    }

    // From /code-review: a reminder moved to another day in the row says "Moved to Thu, Dec 17" once it's saved, and one
    // the server refuses says so, with nothing about moving. With no connection it's kept on the phone, so it has moved
    // (specs/020-offline). Break: the Moved to pill shown over a refusal, or "Couldn't save" with no connection.
    @Test func movedToShowsOnlyOnceSaved() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let thursday = [ReminderItem.Ping(day: "2026-12-17", time: "09:00")]
        let (offline, _) = await store(with: [gym], then: [.offline, .offline, .offline])
        let pill = (title: "Moved to Thu, Dec 17", detail: "Pings you Thu at 9 AM")
        let changing = Task { await offline.changeInRow(gym, pill: pill) { $0.pings = thursday } }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        #expect(await changing.value)
        #expect(offline.pill?.kind == .note(pill.title, detail: pill.detail, sentence: true))
        #expect(offline.board?.reminders.isEmpty == true)

        let (refused, _) = await store(
            with: [gym], then: [.json(.badRequest, #"{"error":"past_ping"}"#), Self.today([gym])])
        // The pencil's card doesn't open on a change that isn't saved.
        #expect(await refused.changeInRow(gym, pill: pill) { $0.pings = thursday } == false)
        #expect(refused.pill?.kind != .note(pill.title, detail: pill.detail, sentence: true))

        let (online, _) = await store(
            with: [gym],
            then: [
                Self.answer(done: false, pings: #"{"day":"2026-12-17","time":"09:00","sent":false}"#), Self.today([]),
            ])
        // Saved with a ping, it asks to send notifications. Break: a first ping added from the row never rings.
        var asked = 0
        let ask = { asked += 1 }
        #expect(await online.changeInRow(gym, pill: pill, askPush: ask) { $0.pings = thursday })
        #expect(online.pill?.kind == .note("Moved to Thu, Dec 17", detail: "Pings you Thu at 9 AM", sentence: true))
        #expect(asked == 1)
    }

    // Tim, 2026-12-23: a reminder moved from its row has Undo, as New day has. Undo sends back the id its change went
    // with, and the row is on its old day again. A change that moves nothing has no pill and sends no id. Break: a pill
    // with no Undo, or a change sent without its id, so the server refuses the Undo.
    @Test func movedFromItsRowHasUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, server) = await store(
            with: [gym],
            then: [
                Self.answer(done: false), Self.today([]), Self.answer(done: false), Self.today([gym]),
                Self.answer(done: false), Self.today([gym]),
            ])
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        #expect(store.board?.reminders.isEmpty == true)
        await store.undo(try #require(store.pill?.undo))
        let moved = try #require(server.requests.firstIndex { $0.method == .patch })
        let undone = try #require(server.requests.firstIndex { $0.path == "/v1/reminders/r1/undo" })
        let sent = try #require(json(server.bodies[moved])?["actionId"] as? String)
        #expect(try #require(json(server.bodies[undone])) as NSDictionary == ["actionId": sent])
        #expect(store.board?.reminders.map(\.id) == ["r1"])
        #expect(store.pill == nil)

        await store.changeInRow(gym) { $0.details = "Bring shoes" }
        let details = try #require(server.requests.lastIndex { $0.method == .patch })
        #expect(try #require(json(server.bodies[details])) as NSDictionary == ["details": "Bring shoes"])
        #expect(store.pill == nil)
    }

    // From /code-review: a ping changed while a move is still being saved, and the move isn't saved. This one sends the
    // day too, and says so. Break: compared with the move as if it were saved, so the day is never sent.
    @Test func aPingAfterAMoveThatFailsSendsTheDayToo() async throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, server) = await store(with: [gym], then: [Self.answer(done: false), Self.today([gym])])
        var due = DuePicking(gym, today: "2026-12-14", now: tenAM)
        due.pick("2026-12-17", now: tenAM)
        due = DuePicking(due.shown, today: "2026-12-14", now: tenAM)
        due.open(0, now: tenAM)
        due.ping?.time = "21:00"
        due.keepPing(now: tenAM)
        #expect(await store.changeDue(due) {})
        let sent = try #require(server.requests.firstIndex { $0.method == .patch })
        #expect(json(server.bodies[sent])?["happensOn"] as? String == "2026-12-17")
        #expect(store.pill?.kind == .note("Moved to Thu, Dec 17", detail: "Pings you Thu at 9 PM", sentence: true))
    }

    // Moved, then moved back before the first move is saved: that goes too, once the first has its answer, though Today
    // hasn't been read since. Break: compared with the day Today last had, so nothing is sent and it stays moved.
    @Test func movedBackBeforeTheMoveIsSavedIsSent() async throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false, day: "2026-12-17"))
        let reading = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: false)], reads: .held(reading))
        var away = DuePicking(gym, today: "2026-12-14", now: tenAM)
        away.pick("2026-12-17", now: tenAM)
        var back = DuePicking(away.shown, today: "2026-12-14", now: tenAM)
        back.pick("2026-12-14", now: tenAM)
        let moving = Task { [away] in await store.changeDue(away) {} }
        await slow.sent()
        let returning = Task { [back] in await store.changeDue(back) {} }
        try await wrongOnesGoOut()
        slow.release()
        #expect(await eventually { changes(server).count == 2 })
        reading.release()
        _ = await (moving.value, returning.value)
        let sent = try #require(server.requests.lastIndex { $0.method == .patch })
        #expect(json(server.bodies[sent])?["happensOn"] as? String == "2026-12-14")
        #expect(store.pill?.kind == .note("Moved to today", detail: "Gym"))
    }

    // A change made after the move ends its Undo on the server, so the pill goes as the change is sent; ✓ with nothing
    // changed leaves it. Remind me's stays: it deletes the reminder, changed or not. Break: an Undo on show that can only
    // be refused, or one lost to a change that wasn't one.
    @Test func aLaterChangeTakesTheMovesUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, _) = await store(
            with: [gym],
            then: [
                Self.answer(done: false), Self.today([gym]), Self.answer(done: false), Self.today([gym]),
                Self.answer(done: false), Self.today([gym]),
            ])
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        await store.changeInRow(gym) { $0.friendId = nil }
        #expect(store.pill?.undo?.reminder == .moved)
        await store.changeWords(gym, from: "Gym", to: "Gym at 6")
        #expect(store.pill == nil)

        store.show(
            .note("Reminder at 6 PM", detail: "Gym"), undo: .init(bubbleId: "r1", changeId: "c1", reminder: .made))
        await store.changeWords(gym, from: "Gym", to: "Gym at 7")
        #expect(store.pill?.undo?.reminder == .made)
    }

    // From /code-review: ticked while its move is still on its way, the tick is sent after it and has the pill. Break: the
    // move reaching the server last, so "Done" shows an Undo the server refuses.
    @Test func aTickWaitsForASlowMove() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        var done = gym
        done.done = true
        let slow = FakeServer.Held(Self.answer(done: false))
        let tick = FakeServer.Held(Self.answer(done: true))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), .held(tick)], reads: Self.today([done]))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await slow.sent()
        let ticking = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        #expect(store.board?.reminders.map(\.done) == [true])
        #expect(changes(server) == ["PATCH /v1/reminders/r1"])
        slow.release()
        #expect(await moving.value)
        #expect(store.pill == nil)
        tick.release()
        await ticking.value
        #expect(changes(server) == ["PATCH /v1/reminders/r1", "POST /v1/reminders/r1/done"])
        #expect(store.pill?.kind == .note("Done", detail: "Gym"))
        #expect(store.pill?.undo?.reminder == .done)
    }

    // From /code-review: deleted while its new words wait for a slow move, they're sent before the delete. Break: the
    // words sent for a reminder that's gone, and "Couldn't save that" over the "Deleted" pill and its Undo.
    @Test func aDeleteWaitsForChangesInLine() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let slow = FakeServer.Held(Self.answer(done: false))
        let words = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), .held(words), .json(.noContent, "")], reads: Self.today([]))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await slow.sent()
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        let deleting = Task { await store.delete(gym) }
        try await wrongOnesGoOut()
        slow.release()
        #expect(await moving.value)
        await words.sent()
        try await wrongOnesGoOut()
        #expect(changes(server) == ["PATCH /v1/reminders/r1", "PATCH /v1/reminders/r1"])
        words.release()
        #expect(await changing.value)
        #expect(await deleting.value)
        #expect(changes(server).last == "DELETE /v1/reminders/r1")
        #expect(store.pill?.undo?.reminder == .delete)
    }

    // From /code-review: new words typed while a swipe back is still on its way are sent after it, and go out as soon as
    // it's answered, with Today still being read. Break: the words getting there first, or waiting for the read, where
    // closing Nudge would lose them.
    @Test func newWordsWaitForASwipeAndNotForToday() async throws {
        var gym = reminder(day: "2026-12-14", pings: [])
        gym.done = true
        let back = FakeServer.Held(Self.answer(done: false))
        let reading = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [.held(back), Self.answer(done: false)], reads: .held(reading))
        let swiping = Task { await store.notDone(gym) }
        await back.sent()
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        try await wrongOnesGoOut()
        #expect(changes(server) == ["POST /v1/reminders/r1/not-done"])
        back.release()
        await reading.sent()
        #expect(await eventually { changes(server).last == "PATCH /v1/reminders/r1" })
        reading.release()
        await swiping.value
        #expect(await changing.value)
    }

    // From /code-review: swiped back, given new words, then swiped again before any of it is answered: the last swipe
    // goes after the words. Break: it joining the first swipe, so "Done" shows an Undo the words then end.
    @Test func aSwipeAfterNewWordsGoesAfterThem() async throws {
        var gym = reminder(day: "2026-12-14", pings: [])
        gym.done = true
        let back = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [.held(back), Self.answer(done: false), Self.answer(done: true)],
            reads: Self.today([gym]))
        let first = Task { await store.notDone(gym) }
        await back.sent()
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        try await wrongOnesGoOut()
        let last = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        #expect(store.board?.reminders.map(\.done) == [true])
        back.release()
        await first.value
        #expect(await changing.value)
        await last.value
        #expect(
            changes(server)
                == ["POST /v1/reminders/r1/not-done", "PATCH /v1/reminders/r1", "POST /v1/reminders/r1/done"])
        #expect(store.pill?.undo?.reminder == .done)
    }

    // From /code-review: a change sent with Try again is in line again. Break: a tick made meanwhile getting there first,
    // so "Done" shows an Undo the older change then ends. One that repeats, since the others wait on this phone.
    @Test func aTickWaitsForAChangeTriedAgain() async throws {
        let gym = reminder(day: "2026-12-14", pings: [], regularId: "g1")
        let again = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [.offline, .offline, .offline, .held(again), Self.answer(done: true)],
            reads: Self.today([gym]))
        let changing = Task { await store.changeInRow(gym) { $0.happensOn = "2026-12-17" } }
        for _ in 0..<2 {
            await clock.waitForSleepers(dueWithin: .seconds(1))
            clock.advance(by: .seconds(1))
        }
        #expect(await !changing.value)
        let trying = Task { await store.tryAgain() }
        await again.sent()
        let ticking = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        // The three that failed and the one sent again: the tick waits.
        #expect(changes(server).count == 4)
        again.release()
        await trying.value
        await ticking.value
        #expect(changes(server).last == "POST /v1/reminders/r1/done")
        #expect(store.pill?.undo?.reminder == .done)
    }

    // From /code-review: the server counts an Undo's 10 s from the first time a change got to it. Break: Try again
    // starting them over, so a change that had been saved all along offers an Undo that's too late.
    @Test func sentAgainItsTenSecondsHaveStarted() async {
        let (last, turn) = (ReminderTurn("r1"), ReminderTurn("r1"))
        last.wait(for: nil)
        turn.wait(for: last)
        last.end()
        await turn.comes()
        let first = turn.began
        turn.wait(for: last)
        await turn.comes()
        #expect(turn.began == first)
    }

    // From /code-review: an Undo that's refused after you changed something else on the reminder says so, since the row
    // stays as it was. Ticked since, "Done" stays. Break: nothing said, or "Couldn't save that" over "Done".
    @Test(arguments: [false, true]) func anUndoThatFailsSaysSoUnlessTickedSince(ticked: Bool) async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(.json(.conflict, #"{"error":"too_late"}"#))
        let reading = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: ticked)], reads: .held(reading))
        let undoing = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: .newDay)) }
        await slow.sent()
        let next = Task {
            if ticked { await store.markDone(gym) } else { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        }
        try await wrongOnesGoOut()
        slow.release()
        #expect(await eventually { changes(server).count == 2 && (!ticked || store.pill != nil) })
        reading.release()
        await undoing.value
        _ = await next.value
        #expect(
            store.pill?.kind
                == (ticked
                    ? .note("Done", detail: "Gym")
                    : .note("Couldn't save that", detail: "Too late to undo.", sentence: true)))
    }

    // From /code-review: ticked while a move's Undo is on its way, the tick is sent after it, and an Undo that then
    // fails says nothing. Break: "Couldn't save that" over "Done", for an Undo the server refused.
    @Test func aTickWaitsForAMovesUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let slow = FakeServer.Held(.json(.conflict, #"{"error":"nothing_to_undo"}"#))
        let tick = FakeServer.Held(Self.answer(done: true))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow), .held(tick)], reads: Self.today([gym]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        let ticking = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        #expect(changes(server) == ["PATCH /v1/reminders/r1", "POST /v1/reminders/r1/undo"])
        slow.release()
        await undoing.value
        #expect(store.pill == nil)
        tick.release()
        await ticking.value
        #expect(
            changes(server)
                == ["PATCH /v1/reminders/r1", "POST /v1/reminders/r1/undo", "POST /v1/reminders/r1/done"])
        #expect(store.pill?.undo?.reminder == .done)
    }

    // From /code-review: the card's change waits for an Undo on its way. Break: the change getting there first, so the
    // server refuses the Undo.
    @Test func theCardsChangeWaitsForAnUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: false)], reads: Self.today([gym]))
        let undoing = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: .newDay)) }
        await slow.sent()
        let changing = Task { await store.sendChange(gym, to: ReminderDraft(what: "Gym at 6", details: "", pings: [])) }
        try await wrongOnesGoOut()
        #expect(changes(server) == ["POST /v1/reminders/r1/undo"])
        slow.release()
        await undoing.value
        _ = await changing.value
        #expect(changes(server) == ["POST /v1/reminders/r1/undo", "PATCH /v1/reminders/r1"])
    }

    // From /code-review: the pencil or the time tapped while a move's Undo is on its way. Break: either opening on
    // Thursday, and a ping picked there for Thursday left on a reminder that's back on Monday.
    @Test func whatIsTappedDuringAnUndoOpensOnTheOldDay() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let moved = reminder(day: "2026-12-17", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let read = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow)], reads: Self.today([moved]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        var opened: [String?] = []
        store.onceSaved(moved, busy: false) { opened.append($0.day) }
        #expect(opened == ["2026-12-17"])
        server.today = .held(read)
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        store.onceSaved(moved, busy: false) { opened.append($0.day) }
        try await wrongOnesGoOut()
        slow.release()
        await read.sent()
        // Answered, but Today doesn't show it yet.
        store.onceSaved(moved, busy: false) { opened.append($0.day) }
        try await wrongOnesGoOut()
        #expect(opened == ["2026-12-17"])
        read.release()
        await undoing.value
        #expect(await eventually { opened == ["2026-12-17", "2026-12-14", "2026-12-14"] })
    }

    // From /code-review: the same tap when the Undo is saved and Today can't be read after it. Break: the pencil
    // opening on Thursday, from the board before the Undo.
    @Test func whatIsTappedDuringAnUndoOpensOnTheOldDayWithoutToday() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let moved = reminder(day: "2026-12-17", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow)], reads: Self.today([moved]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        #expect(store.board?.reminders.first?.day == "2026-12-17")
        let undo = try #require(store.pill?.undo)
        server.today = .offline
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        var opened: [String?] = []
        store.onceSaved(moved, busy: false) { opened.append($0.day) }
        slow.release()
        await undoing.value
        #expect(await eventually { !opened.isEmpty })
        #expect(opened == ["2026-12-14"])
    }

    // From /code-review: the pencil waits for a move to be saved, and Undo is tapped meanwhile. Break: the card opening
    // on Thursday as soon as the move is saved, with its Undo still out.
    @Test func anUndoTappedWhileThePencilWaitsCountsToo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let read = FakeServer.Held(Self.today([reminder(day: "2026-12-17", pings: [])]))
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow)], reads: .held(read))
        let saving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await read.sent()
        var opened: [String?] = []
        store.onceSaved(gym, after: saving, busy: false) { opened.append($0.day) }
        let undo = try #require(store.pill?.undo)
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        server.today = Self.today([gym])
        read.release()
        _ = await saving.value
        try await wrongOnesGoOut()
        #expect(opened.isEmpty)
        slow.release()
        await undoing.value
        #expect(await eventually { opened == ["2026-12-14"] })
    }

    // The same tap when the Undo can't be saved, and when something else was opened while it waited. Break: a card over
    // "Couldn't save · Try again", on a day the Undo may still change, or over what was opened.
    @Test(arguments: [true, false]) func whatIsTappedDuringAnUndoCanStayShut(offline: Bool) async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(offline ? .offline : Self.answer(done: false))
        let (store, _) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow), .offline, .offline], reads: Self.today([gym]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        var opened = 0
        store.onceSaved(gym, busy: !offline) { _ in opened += 1 }
        slow.release()
        if offline { await giveUp() }
        await undoing.value
        try await wrongOnesGoOut()
        #expect(opened == 0)
        #expect((store.pill?.kind == .couldntSave) == offline)
        // Nothing on its way any more: the next tap opens at once.
        store.onceSaved(gym, busy: false) { _ in opened += 1 }
        #expect(opened == 1)
    }

    // From /code-review: "Make it a promise", or the reminder tapped in Coming up, while a move's Undo is on its way.
    // Break: either card opening on Thursday, the day it's about to leave.
    @Test(arguments: [true, false]) func theOtherWaysToItWaitForItsUndo(asPromise: Bool) async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let moved = reminder(day: "2026-12-17", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow)], reads: Self.today([moved]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        server.today = Self.today([gym])
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        if asPromise { store.makePromise(from: moved, friend: nil) } else { store.editFromComingUp(moved) }
        try await wrongOnesGoOut()
        #expect(store.sheet == nil)
        slow.release()
        await undoing.value
        #expect(await eventually { store.sheet != nil })
        switch store.sheet {
        case .card(.new(_, _, let day, _)): #expect(asPromise && day == "2026-12-14")
        case .editReminder(let opened, _, _): #expect(!asPromise && opened.day == "2026-12-14")
        default: Issue.record("the wrong card")
        }
    }

    // The same tap in Coming up when you go to another tab before the Undo is answered. Break: the card over Friends.
    @Test func aReminderTappedInComingUpStaysShutOnAnotherTab() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, _) = await store(
            with: [gym], then: [Self.answer(done: false), .held(slow)], reads: Self.today([gym]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        store.tab = .comingUp
        let undoing = Task { await store.undo(undo) }
        await slow.sent()
        store.editFromComingUp(gym)
        store.tab = .friends
        slow.release()
        await undoing.value
        try await wrongOnesGoOut()
        #expect(store.sheet == nil)
    }

    // From /code-review: a new day is saved, from the row or the card, and Today can't be read after it. Break: the row
    // still on Saturday, so the pencil opens there.
    @Test(arguments: [true, false]) func aSavedDayShowsWithoutToday(fromTheCard: Bool) async throws {
        let gym = reminder(day: "2026-12-12", pings: [])
        let (store, _) = await store(with: [gym], then: [Self.answer(done: false)], reads: .offline)
        if fromTheCard {
            let card = ReminderDraft(what: "Gym", details: "", happensOn: "2026-12-14", pings: [])
            _ = await store.sendChange(gym, to: card)
        } else {
            await store.changeInRow(gym) { $0.happensOn = "2026-12-14" }
        }
        #expect(store.board?.reminders.map(\.day) == ["2026-12-14"])
    }

    // New words, saved the same way. Break: tapped in Coming up, its card opening with the old ones, from Today's copy.
    @Test func newWordsShowWithoutToday() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let (store, _) = await store(with: [gym], then: [Self.answer(done: false, what: "Swim")], reads: .offline)
        await store.changeWords(gym, from: "Gym", to: "Swim")
        #expect(store.board?.reminders.map(\.what) == ["Swim"])
    }

    // From /code-review: a late reminder's details change in its row. Break: "Still need it?" gone until Today is read
    // again, since the change's own answer doesn't say how late it is.
    @Test func aLateOneStaysLateOnceChanged() async throws {
        let gym = reminder(day: "2026-12-11", pings: [], daysLate: 3)
        let (store, _) = await store(
            with: [gym], then: [Self.answer(done: false, day: "2026-12-11")], reads: .offline)
        await store.changeInRow(gym) { $0.details = "Bring a towel" }
        #expect(store.board?.reminders.map(\.daysLate) == [3])
    }

    // From /code-review: saved from the card, new words end the move's Undo on the server. Break: "Moved to Thu" keeping
    // an Undo that would be refused.
    @Test func theCardsChangeTakesTheMovesUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let (store, _) = await store(
            with: [gym], then: [Self.answer(done: false), Self.answer(done: false)], reads: Self.today([gym]))
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        #expect(store.pill?.undo?.reminder == .moved)
        _ = await store.sendChange(gym, to: ReminderDraft(what: "Gym at 6", details: "", pings: []))
        #expect(store.pill == nil)
    }

    // From /code-review: a move the server refuses, then a tick that waited for it, on a slow connection. Break:
    // "Couldn't save that" over the tick's pill and its Undo once Today has been read.
    @Test func aRefusedMoveSaysSoBeforeTheTicksPill() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        var done = gym
        done.done = true
        let slow = FakeServer.Held(.json(.badRequest, #"{"error":"past_ping"}"#))
        let read = FakeServer.Held(Self.today([done]))
        let (store, _) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: true)], reads: .held(read))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await slow.sent()
        let ticking = Task { await store.markDone(gym) }
        slow.release()
        #expect(await eventually { store.pill?.undo?.reminder == .done })
        read.release()
        #expect(await !moving.value)
        await ticking.value
        #expect(store.pill?.undo?.reminder == .done)
    }

    // From /code-review: new words after a tick the server refuses go out once it has said so. Break: them waiting for
    // Today to be read, and lost if Nudge is closed before that.
    @Test func newWordsDoNotWaitForTodayAfterARefusedTick() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let tick = FakeServer.Held(.json(.badRequest, #"{"error":"bad_request"}"#))
        let read = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [.held(tick), Self.answer(done: false)], reads: .held(read))
        let ticking = Task { await store.markDone(gym) }
        await tick.sent()
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        try await wrongOnesGoOut()
        tick.release()
        #expect(await eventually { changes(server).count == 2 })
        read.release()
        await ticking.value
        #expect(await changing.value)
    }

    // From /code-review: brought back and moved right after, and the server refuses the swipe back. The move has its Undo
    // while Today is still being read. Break: the refused swipe taken for a newer one, and the move saved with nothing
    // said.
    @Test func movedAfterARefusedSwipeItHasUndo() async throws {
        var gym = reminder(day: "2026-12-14", pings: [])
        gym.done = true
        let back = FakeServer.Held(.json(.badRequest, #"{"error":"bad_request"}"#))
        let read = FakeServer.Held(Self.today([gym]))
        let (store, _) = await store(
            with: [gym], then: [.held(back), Self.answer(done: true)], reads: .held(read))
        let swiping = Task { await store.notDone(gym) }
        await back.sent()
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        try await wrongOnesGoOut()
        back.release()
        #expect(await eventually { store.pill?.undo?.reminder == .moved })
        read.release()
        await swiping.value
        #expect(await moving.value)
        #expect(store.pill?.undo?.reminder == .moved)
    }

    // From /code-review: ticked while a slow move is on its way, and swiped back before the tick's turn: only the last
    // swipe is sent. Break: the tick sent first, and left on the server if the connection drops right after it.
    @Test func aTickTakenBackInLineIsNotSent() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, server) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: false), Self.answer(done: false)],
            reads: Self.today([gym]))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await slow.sent()
        let ticking = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        let back = Task { await store.notDone(gym) }
        try await wrongOnesGoOut()
        slow.release()
        #expect(await moving.value)
        await ticking.value
        await back.value
        #expect(changes(server) == ["PATCH /v1/reminders/r1", "POST /v1/reminders/r1/not-done"])
        #expect(store.board?.reminders.map(\.done) == [false])
        // Swiped back, the move's pill still says where it went. The not-done ends its Undo on the server.
        #expect(store.pill?.kind == .note("Moved to Thu, Dec 17", detail: "Gym"))
        #expect(store.pill?.undo == nil)
    }

    // From /code-review: a New day's Undo that couldn't be saved waits behind Try again, and the reminder, ticked on
    // another phone since, is brought back. Break: Try again on offer, for an Undo that would be refused.
    @Test func broughtBackItDropsAnUndoThatWaits() async throws {
        var gym = reminder(day: "2026-12-14", pings: [])
        gym.done = true
        let (store, server) = await store(
            with: [gym], then: Array(repeating: .offline, count: 3) + [Self.answer(done: false)],
            reads: Self.today([gym]))
        let undoing = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: .newDay)) }
        await giveUp()
        await undoing.value
        #expect(store.pill?.kind == .couldntSave)
        await store.notDone(gym)
        #expect(store.pill == nil)
        await store.tryAgain()
        #expect(changes(server).count == 4)
    }

    // From /code-review: a move and new words, neither saved, are sent again one after the other, and the words end the
    // move's Undo on the server. Break: "Moved to Thu" keeping an Undo that would be refused. One that repeats, since the
    // others wait on this phone.
    @Test func wordsSentAgainTakeTheMovesUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [], regularId: "g1")
        let (store, server) = await store(
            with: [gym],
            then: Array(repeating: .offline, count: 6) + [Self.answer(done: false), ChangeRepeatingReminderTests.rule],
            reads: Self.today([gym]))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await giveUp()
        _ = await moving.value
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        await giveUp()
        _ = await changing.value
        await store.tryAgain()
        #expect(changes(server).suffix(2) == ["POST /v1/reminders/r1/new-day", "PATCH /v1/regulars/g1"])
        #expect(store.pill == nil)
    }

    // From /code-review: no answer to an Undo, with new words waiting behind it, which end it on the server: the pill
    // says it can't be undone. Break: Try again on offer, for an Undo that would be refused.
    @Test(arguments: [TodayStore.ReminderUndo.moved, .newDay])
    func anUndoWithNewWordsBehindItIsNotTriedAgain(of what: TodayStore.ReminderUndo) async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let (store, server) = await store(
            with: [gym], then: Array(repeating: .offline, count: 3) + [Self.answer(done: false)],
            reads: Self.today([gym]))
        let undoing = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: what)) }
        await clock.waitForSleepers(dueWithin: .seconds(1))
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        try await wrongOnesGoOut()
        await giveUp()
        await undoing.value
        _ = await changing.value
        #expect(
            store.pill?.kind
                == .note(
                    "Couldn't save that", detail: "It can't be undone now. You can still change it yourself.",
                    sentence: true))
        await store.tryAgain()
        #expect(changes(server).count == 4)
    }

    // From /code-review: an Undo is saved and Today is slow to read after it. Meanwhile it's moved again, and that move's
    // Undo gets no answer. Break: the older Undo taking the newer one's Try again away once Today has been read.
    @Test func anOlderUndoLeavesTheNewerOnesTryAgain() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let reading = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym],
            then: [Self.answer(done: false), Self.answer(done: false)] + Array(repeating: .offline, count: 3)
                + [Self.answer(done: false)], reads: .held(reading))
        let older = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: .moved)) }
        await reading.sent()
        server.today = Self.today([gym])
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(store.pill?.undo)
        let newer = Task { await store.undo(undo) }
        await giveUp()
        await newer.value
        #expect(store.pill?.kind == .couldntSave)
        reading.release()
        await older.value
        #expect(store.pill?.kind == .couldntSave)
        await store.tryAgain()
        #expect(changes(server).count == 6)
    }

    // From /code-review: Remind me's Undo gets no answer, and the row is ticked and swiped back before it gives up.
    // Break: the swipe back taking the Undo out from behind Try again, which then does nothing.
    @Test func aSwipeBackLeavesRemindMesUndoToTryAgain() async throws {
        let gym = reminder(day: "2026-12-14", pings: [])
        let (store, server) = await store(
            with: [gym],
            then: Array(repeating: .offline, count: 3)
                + [Self.answer(done: false), .json(.noContent, ""), .json(.noContent, "")], reads: Self.today([gym]))
        let undoing = Task { await store.undo(TodayStore.Undo(bubbleId: "r1", changeId: "c1", reminder: .made)) }
        await clock.waitForSleepers(dueWithin: .seconds(1))
        let ticking = Task { await store.markDone(gym) }
        try await wrongOnesGoOut()
        let bringingBack = Task { await store.notDone(gym) }
        try await wrongOnesGoOut()
        await giveUp()
        await undoing.value
        await ticking.value
        await bringingBack.value
        #expect(store.pill?.kind == .couldntSave)
        await store.tryAgain()
        #expect(
            changes(server).suffix(2) == ["DELETE /v1/reminders/r1", "DELETE /v1/recently-deleted/reminders/r1"])
    }

    // From /code-review: a move's Undo goes out while Today is still being read after the move. Break: it waiting for a
    // slow read, past the 10 s the server gives it.
    @Test func aMovesUndoDoesNotWaitForToday() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let reading = FakeServer.Held(Self.today([gym]))
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), Self.answer(done: false)], reads: .held(reading))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await reading.sent()
        let undo = try #require(store.pill?.undo)
        let undoing = Task { await store.undo(undo) }
        #expect(await eventually { changes(server).last == "POST /v1/reminders/r1/undo" })
        reading.release()
        await undoing.value
        #expect(await moving.value)
    }

    // From /code-review: moved right after a swipe back that's still on its way, it has its Undo: the swipe is older.
    // Break: the swipe taken for a newer one, and the move saved with nothing said.
    @Test func movedAfterASwipeBackItHasUndo() async throws {
        var gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        gym.done = true
        let back = FakeServer.Held(Self.answer(done: false))
        let (store, _) = await store(
            with: [gym], then: [.held(back), Self.answer(done: false)], reads: Self.today([gym]))
        let swiping = Task { await store.notDone(gym) }
        await back.sent()
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        try await wrongOnesGoOut()
        back.release()
        await swiping.value
        #expect(await moving.value)
        #expect(store.pill?.kind == .note("Moved to Thu, Dec 17", detail: "Gym"))
        #expect(store.pill?.undo?.reminder == .moved)
    }

    // From /code-review: new words typed while the move is still on its way. The pill says where it went, with no Undo:
    // the server ends it with the words. Break: nothing said about the move, or an Undo that can only be refused.
    @Test func movedThenRewordedItSaysWhereWithoutUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let slow = FakeServer.Held(Self.answer(done: false))
        let (store, _) = await store(
            with: [gym], then: [.held(slow), Self.answer(done: false)], reads: Self.today([gym]))
        let moving = Task { await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" } }
        await slow.sent()
        let changing = Task { await store.changeWords(gym, from: "Gym", to: "Gym at 6") }
        try await wrongOnesGoOut()
        slow.release()
        #expect(await moving.value)
        #expect(await changing.value)
        #expect(store.pill?.kind == .note("Moved to Thu, Dec 17", detail: "Gym"))
        #expect(store.pill?.undo == nil)
    }

    /// What was asked of the server, without Today being read.
    private func changes(_ server: FakeServer) -> [String] {
        server.requests.filter { $0.method != .get }.map { "\($0.method.rawValue) \($0.path ?? "")" }
    }

    /// The two pauses of a save that never gets an answer.
    private func giveUp() async {
        for _ in 0..<2 {
            await clock.waitForSleepers(dueWithin: .seconds(1))
            clock.advance(by: .seconds(1))
        }
    }

    /// Time for a request that should have waited its turn to go out.
    private func wrongOnesGoOut() async throws { try await Task.sleep(for: .milliseconds(50)) }

    // From /code-review: deleted right after a move, the move's Undo goes as the delete is sent. Break: an Undo on show
    // that can only be refused.
    @Test func deletingItTakesTheMovesUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, _) = await store(
            with: [gym],
            then: [Self.answer(done: false), Self.today([gym]), .offline, .json(.noContent, ""), Self.today([])])
        await store.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        #expect(store.pill?.undo?.reminder == .moved)
        let deleting = Task { await store.delete(gym) }
        await clock.waitForSleepers(dueWithin: .seconds(1))
        #expect(store.pill == nil)
        clock.advance(by: .seconds(1))
        #expect(await deleting.value)
        #expect(store.pill?.undo?.reminder == .delete)
    }

    // An Undo that doesn't work says what happened (Tim, 2026-12-23): refused, that it's too late to take back and what
    // to do; with no signal, Try again. Break: the pill going with nothing said, so the reminder looks moved back.
    @Test func anUndoneMoveThatFailsSaysSo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let moved: [FakeServer.Answer] = [Self.answer(done: false), Self.today([])]
        let (refused, _) = await store(
            with: [gym], then: moved + [.json(.conflict, #"{"error":"nothing_to_undo"}"#), Self.today([])])
        await refused.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        await refused.undo(try #require(refused.pill?.undo))
        #expect(
            refused.pill?.kind
                == .note(
                    "Couldn't save that", detail: "It can't be undone now. You can still change it yourself.",
                    sentence: true))

        let (offline, offlineServer) = await store(with: [gym], then: moved + [.offline, .offline, .offline])
        await offline.changeInRow(gym, pill: toThursday) { $0.happensOn = "2026-12-17" }
        let undo = try #require(offline.pill?.undo)
        let undoing = Task { await offline.undo(undo) }
        for _ in 0..<2 {
            await clock.waitForSleepers(dueWithin: .seconds(1))
            clock.advance(by: .seconds(1))
        }
        await undoing.value
        #expect(offline.pill?.kind == .couldntSave)

        // Changed since, Try again goes: the server would refuse that Undo by now.
        offlineServer.answers = [Self.answer(done: false), Self.today([gym])]
        await offline.changeInRow(gym) { $0.details = "Bring shoes" }
        #expect(offline.pill == nil)
        let sent = offlineServer.requests.count
        await offline.tryAgain()
        #expect(offlineServer.requests.count == sent)
    }

    // Spec 4 and 5: a tick with nothing still to come moves it under Done at once, with the Undo pill; Undo sends the
    // same action id back and it's back to do. Break: Undo going to the bubbles' route, or the row leaving the tray.
    @Test func tickThenUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "09:00")])
        var ticked = gym
        ticked.done = true
        let (store, server) = await store(
            with: [gym],
            then: [Self.answer(done: true), Self.today([ticked]), Self.answer(done: false), Self.today([gym])])
        await store.markDone(gym)
        #expect(store.board?.reminders.map(\.done) == [true])
        #expect(store.pill?.kind == .note("Done", detail: "Gym"))
        let undo = try #require(store.pill?.undo)
        await store.undo(undo)

        let paths = server.requests.map { $0.path ?? "" }
        #expect(paths.contains("/v1/reminders/r1/done"))
        #expect(paths.contains("/v1/reminders/r1/undo"))
        #expect(server.bodies[1] == server.bodies[3])
        #expect(store.board?.reminders.map(\.id) == ["r1"])
        #expect(store.board?.reminders.map(\.done) == [false])
    }

    // Spec 4 (Tim, 2026-12-22): a done one swiped right is back to do, sent to its own route, with no pill. If the server
    // says no, it's under Done again. Break: it staying under Done, a pill, or a refused one left looking not done.
    @Test func aDoneOneComesBack() async throws {
        var gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        gym.done = true
        var back = gym
        back.done = false
        let (store, server) = await store(
            with: [gym], then: [Self.answer(done: false), Self.today([back]), .json(.notFound, ""), Self.today([gym])])
        await store.notDone(gym)
        #expect(server.requests.last(where: { $0.method == .post })?.path == "/v1/reminders/r1/not-done")
        #expect(store.board?.reminders.map(\.done) == [false])
        #expect(store.pill == nil)

        await store.notDone(gym)
        #expect(store.board?.reminders.map(\.done) == [true])
    }

    // From /code-review: a tick whose answer came but couldn't be read may well have saved; Today, read again, tells
    // which, and the row stays as it says. One that got no answer at all stays done, and is sent later
    // (specs/020-offline, "Saving"). Break: the row put back after the read, so a saved tick shows still to do.
    @Test func aTickWithAnUnreadableAnswerShowsWhatTodaySays() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        var done = gym
        done.done = true
        let (unread, _) = await store(with: [gym], then: [.json(.ok, "{not json"), Self.today([done])])
        await unread.markDone(gym)
        #expect(unread.board?.reminders.map(\.done) == [true])
        #expect(unread.pill == nil)

        let (offline, _) = await store(with: [gym], then: [.offline, .offline, .offline])
        let ticking = Task { await offline.markDone(gym) }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await ticking.value
        #expect(offline.board?.reminders.map(\.done) == [true])
    }

    // From /code-review: typing in a done one's details bubble, Today read again with it still under Done keeps the
    // bubble; it closes when the reminder goes, or moves under Done or back. Break: any read of Today closing a done
    // one's bubble, losing what was typed.
    @Test func aDoneOnesBubbleStaysWhenTodayReadsAgain() {
        var done = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        done.done = true
        var back = done
        back.done = false
        #expect(!RemindersTray.moved("r1", from: [done], to: [done]))
        #expect(RemindersTray.moved("r1", from: [done], to: [back]))
        #expect(RemindersTray.moved("r1", from: [done], to: []))
    }

    // From /code-review: a ticked one brought back takes the tick's Undo with it, which the server would now refuse
    // ("Couldn't save that" for something that went fine). Break: the Done pill and its Undo staying.
    @Test func bringingOneBackTakesTheTicksUndo() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        var done = gym
        done.done = true
        let (store, _) = await store(
            with: [gym],
            then: [Self.answer(done: true), Self.today([done]), Self.answer(done: false), Self.today([gym])])
        await store.markDone(gym)
        #expect(store.pill?.undo != nil)
        await store.notDone(done)
        #expect(store.pill == nil)
    }

    // Spec 5: New day › This weekend sends the coming Saturday (worked out from Today's day); No day yet sends none.
    // Break: sending the phone's own date, or "this_weekend" words the route doesn't take.
    @Test func newDaySendsTheDay() async throws {
        let late = reminder(day: "2026-12-11", pings: [("2026-12-11", "09:00")], daysLate: 3)
        let (store, server) = await store(
            with: [late], then: [Self.answer(done: false), Self.today([]), Self.answer(done: false), Self.today([])])
        await store.newDay(late, .thisWeekend)
        #expect(store.pill?.kind == .note("Moved to Sat", detail: "Gym"))
        await store.newDay(late, .noDayYet)
        let first = try #require(json(server.bodies[1]))
        #expect(first["day"] as? String == "2026-12-19")
        let second = try #require(json(server.bodies[3]))
        #expect(second["day"] == nil || second["day"] is NSNull)
    }

    // Spec 11: a deleted reminder can come back; the pill's Undo restores it. Break: Undo sending the answers' undo,
    // which the server refuses for a delete.
    @Test func deleteThenUndoRestores() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, server) = await store(
            with: [gym], then: [.json(.noContent, ""), Self.today([]), Self.answer(done: false), Self.today([gym])])
        await store.delete(gym)
        #expect(store.board?.reminders.isEmpty == true)
        await store.undo(try #require(store.pill?.undo))
        #expect(server.requests.last(where: { $0.method == .post })?.path == "/v1/reminders/r1/restore")
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // Spec 6: tapping a row opens its card to change it, and Save sends only what changed (plan.md: `pings` replaces
    // the ones not sent yet). Here Sam is taken off (Just me) and the words change; then a ping is added at 10 AM,
    // when the 9:30 one has come due. Break: sending a sent or come-due ping back (the server refuses a past ping, so
    // the change can't be saved), or a cleared friend left out so Sam stays on it.
    @Test func aChangeSendsOnlyWhatChanged() async throws {
        let photos = ReminderItem(
            id: "r1", friendId: "f1", what: "Send Sam the photos", details: "", happensOn: "2026-12-20",
            day: "2026-12-20",
            pings: [
                .init(day: "2026-12-13", time: "09:00", sent: true), .init(day: "2026-12-14", time: "09:30"),
                .init(day: "2026-12-18", time: "09:00"),
            ])
        let server = FakeServer([Self.answer(done: false), Self.answer(done: false)])
        let api = APIClient.make(config: config, transport: server, accessToken: { realToken })
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        var draft = ReminderDraft(
            what: "Send the photos ", details: "", friendId: nil, happensOn: "2026-12-20", pings: photos.pings)

        _ = await ReminderCalls.change(api, photos, to: draft, now: tenAM)
        let first = try #require(json(server.bodies[0]))
        #expect(first["what"] as? String == "Send the photos")
        #expect(first["remove"] as? [String] == ["friend"])
        #expect(first["pings"] == nil && first["happensOn"] == nil && first["details"] == nil)

        draft.pings = photos.pings + [.init(day: "2026-12-19", time: "18:00")]
        _ = await ReminderCalls.change(api, photos, to: draft, now: tenAM)
        let second = try #require(json(server.bodies[1]))
        let pings = try #require(second["pings"] as? [[String: String]])
        #expect(pings == [["day": "2026-12-18", "time": "09:00"], ["day": "2026-12-19", "time": "18:00"]])
    }

    // Tim's pick on the quick reminder board (2026-12-21): the words changed right in the tray send only the words,
    // without the spaces around them; words left empty or unchanged send nothing. Changed back while the first change
    // is still on its way, the old words are sent again (from /code-review on #762). Break: the pings sent back too (a
    // come-due one makes the server refuse the change), cleared words sent, which the server refuses, or a change back
    // compared with the board's words, so the server keeps the first change.
    @Test func changingTheWordsInTheTraySendsOnlyTheWords() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let (store, server) = await store(
            with: [gym],
            then: [Self.answer(done: false), Self.today([gym]), Self.answer(done: false), Self.today([gym])])
        await store.changeWords(gym, from: "Gym", to: "  ")
        await store.changeWords(gym, from: "Gym", to: "Gym ")
        #expect(server.bodies.count == 1, "Only Today's read")

        await store.changeWords(gym, from: "Gym", to: " Gym at 6 ")
        let change = try #require(server.requests.lastIndex { $0.method == .patch })
        #expect(server.requests[change].path == "/v1/reminders/r1")
        let sent = try #require(json(server.bodies[change]))
        #expect(sent as NSDictionary == ["what": "Gym at 6"])

        await store.changeWords(gym, from: "Gym at 6", to: "Gym")
        let back = try #require(server.requests.lastIndex { $0.method == .patch })
        #expect(back > change)
        #expect(try #require(json(server.bodies[back])) as NSDictionary == ["what": "Gym"])
    }

    // Spec "Smaller rules": "Make it a promise" opens the promise card with the reminder's words, friend and day, and
    // saving the promise deletes the reminder (Tim, 2026-12-22), so the plan shows once, as the promise. Break: the
    // card opening blank, or the reminder marked done, so it waits under Done with a tick as if the plan had happened.
    @Test func makingItAPromiseFillsTheCardAndDeletesTheReminder() async throws {
        // A friend's reminder while Friends hasn't loaded: no card, rather than a promise to yourself in their place.
        let photos = ReminderItem(
            id: "r2", friendId: "f1", what: "Send Sam the photos from the wedding at the lake house", details: "",
            happensOn: nil, day: "2026-12-16", pings: [])
        let gym = reminder(day: "2026-12-16", pings: [("2026-12-14", "09:00")])
        let (store, server) = await store(with: [gym], then: [.json(.noContent, ""), Self.today([])])
        let sam = FriendItem(
            id: "f1", name: "Sam", firstName: "Sam", middleName: nil, lastName: nil, contactId: nil, rhythmDays: nil,
            birthday: nil, pips: 3, onBreak: nil, status: "")
        store.makePromise(from: gym, friend: sam)
        guard case .card(.new(let friends, let text, let day, let from)) = store.sheet else {
            Issue.record("no promise card")
            return
        }
        #expect(friends.map(\.id) == ["f1"] && text == "Gym" && day == "2026-12-16" && from == gym)
        store.sheet = nil
        store.makePromise(from: photos, friend: nil)
        #expect(store.sheet == nil)
        // A promise's title is at most 40 characters: the card opens with the words cut to fit, so it can be saved.
        store.makePromise(from: photos, friend: sam)
        guard case .card(.new(_, let cut, _, _)) = store.sheet else {
            Issue.record("no promise card")
            return
        }
        #expect(cut == "Send Sam the photos from the wedding at ")
        await store.reminderBecamePromise(gym)
        let sent = server.requests.filter { $0.method != .get }.map { "\($0.method) \($0.path ?? "")" }
        #expect(sent == ["DELETE /v1/reminders/r1"])
        #expect(store.board?.reminders.isEmpty == true)
    }

    // Spec "Smaller rules": Remind me after a call-off or a rhythm renewal saves at once, for today at the server's
    // default time (no pings sent), and the pill says when it pings, "Reminder at 4:15 PM", with Undo. Undo deletes it
    // for good, so it isn't left in Recently deleted. Break: the old "Reminders are coming soon" pill and nothing
    // saved, pings sent from the phone's clock, or Undo leaving the reminder in the tray or in Recently deleted.
    @Test func remindMeSavesForTodayAndUndoDeletesIt() async throws {
        let saved = FakeServer.Answer.json(
            .created,
            #"{"id":"r1","friendId":"sam","what":"Basketball","details":"","happensOn":null,"day":"2026-12-14","#
                + #""pings":[{"day":"2026-12-14","time":"16:15","sent":false}],"promiseId":null,"on":true,"#
                + #""done":false}"#)
        let shown = reminder(day: "2026-12-14", pings: [("2026-12-14", "16:15")])
        let (store, server) = await store(
            with: [],
            then: [saved, Self.today([shown]), .json(.noContent, ""), .json(.noContent, ""), Self.today([])])
        await store.remindMe(friendId: "sam", what: "Basketball")

        let made = zip(server.requests, server.bodies).first { $0.0.method == .post && $0.0.path == "/v1/reminders" }
        let body = try #require(made?.1)
        let sent = try #require(json(body))
        #expect(sent["friendId"] as? String == "sam" && sent["what"] as? String == "Basketball")
        #expect(sent["pings"] == nil && sent["happensOn"] == nil)
        #expect(store.pill?.kind == .note("Reminder at 4:15 PM", detail: "Basketball"))
        #expect(store.board?.reminders.map(\.id) == ["r1"])

        await store.undo(try #require(store.pill?.undo))
        let deletes = server.requests.filter { $0.method == .delete }.map { $0.path ?? "" }
        #expect(deletes == ["/v1/reminders/r1", "/v1/recently-deleted/reminders/r1"])
        #expect(store.board?.reminders.isEmpty == true)
    }

    // Remind me is a first reminder like any other: with a ping to send it asks for notifications (else the ping never
    // arrives), and Today is read again so the tray has the row. Break: Remind me saving without the ask, or without the
    // tray reading again.
    @Test func remindMeAsksForNotificationsAndShowsTheRowInTheTray() async {
        let saved = FakeServer.Answer.json(
            .created,
            #"{"id":"r1","friendId":"sam","what":"Basketball","details":"","happensOn":null,"day":"2026-12-14","#
                + #""pings":[{"day":"2026-12-14","time":"16:15","sent":false}],"promiseId":null,"on":true,"#
                + #""done":false}"#)
        let shown = reminder(day: "2026-12-14", pings: [("2026-12-14", "16:15")])
        let (store, _) = await store(with: [], then: [saved, Self.today([shown])])
        var asked = 0
        await store.remindMe(friendId: "sam", what: "Basketball", askPush: { asked += 1 })
        #expect(asked == 1)
        #expect(store.board?.reminders.map(\.id) == ["r1"])
    }

    // An Undo tried again after both of its deletes went through (only the answer was lost) finds the reminder gone
    // twice over: that's what Undo wanted, so it counts as done. Break: "Couldn't save that" for an Undo that worked.
    @Test func undoingRemindMeAgainAfterItWentThroughCountsAsDone() async {
        let gone = FakeServer.Answer.json(.notFound, #"{"error":"not_found"}"#)
        let api = APIClient.make(config: config, transport: FakeServer([gone, gone]), accessToken: { realToken })
        guard case .saved = await ReminderCalls.forget(api, id: "r1") else {
            Issue.record("not counted as done")
            return
        }
    }

    // MARK: Helpers

    private func reminder(
        day: String?, pings: [(String, String)], daysLate: Int? = nil, regularId: String? = nil
    ) -> ReminderItem {
        ReminderItem(
            id: "r1", friendId: nil, what: "Gym", details: "", happensOn: nil, day: day,
            pings: pings.map { .init(day: $0.0, time: $0.1) }, daysLate: daysLate, regularId: regularId)
    }

    /// `reads`: what every read of Today after the first gets, so `answers` are only for what's changed.
    private func store(
        with reminders: [ReminderItem], then answers: [FakeServer.Answer], reads: FakeServer.Answer? = nil
    ) async -> (TodayStore, FakeServer) {
        let server = FakeServer([Self.today(reminders)] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        server.today = reads
        return (store, server)
    }

    private static func today(_ reminders: [ReminderItem]) -> FakeServer.Answer {
        let rows = reminders.map { r in
            let pings = r.pings.map { #"{"day":"\#($0.day)","time":"\#($0.time)","sent":false}"# }
            return #"{"id":"\#(r.id)","friendId":null,"what":"\#(r.what)","details":"","happensOn":null,"#
                + #""day":"\#(r.day ?? "")","pings":[\#(pings.joined(separator: ","))],"promiseId":null,"#
                + #""on":true,"done":\#(r.done),"daysLate":\#(r.daysLate.map(String.init) ?? "null")}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-14","name":"Mon","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[\#(rows.joined(separator: ","))]}"#)
    }

    private static func answer(
        done: Bool, what: String = "Gym", day: String = "2026-12-14", pings: String = ""
    ) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"id":"r1","friendId":null,"what":"\#(what)","details":"","happensOn":null,"day":"\#(day)","#
                + #""pings":[\#(pings)],"promiseId":null,"on":true,"done":\#(done)}"#)
    }

    /// Without when it was tapped, which `WaitingRemindersTests` looks at.
    private func json(_ body: String) -> [String: Any]? {
        var sent = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        sent?["madeAt"] = nil
        return sent
    }
}

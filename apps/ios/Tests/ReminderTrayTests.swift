import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Today's reminders tray (specs/012-reminders, spec 4 and 5, "Smaller rules"): what a row says, ticking (and "Keep
/// your reminder for…?"), "Still need it?" and Undo, against a fake server. Monday Dec 14 2026.
@MainActor struct ReminderTrayTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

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

    // Spec 2 and 4: a row shows its time, or its day when that isn't today ("Sun"). Today's time is the next ping still
    // to come; a 1 AM Tuesday ping is Monday's (the day ends at 3 AM). Break: Sam's photos showing "6 PM" though it's
    // Sunday's, or a ping already gone by showing over the one still to come.
    @Test func aRowsTimeOrDay() throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "18:00"), ("2026-12-18", "09:00")])
        #expect(ReminderWords.when(photos, today: "2026-12-14", now: tenAM) == "Sun")
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "09:00"), ("2026-12-14", "18:00")])
        #expect(ReminderWords.when(gym, today: "2026-12-14", now: tenAM) == "6 PM")
        let bins = reminder(day: "2026-12-14", pings: [("2026-12-15", "01:00")])
        #expect(ReminderWords.when(bins, today: "2026-12-14", now: tenAM) == "1 AM")
    }

    // Frame A6 (Tim, 2026-12-22): "🔔 Pings 6 PM · Sam" with a ping; "Pinged 9 AM · for Sun" once its last ping
    // has rung before its day; with none, just its day as before. Break: a bell on a reminder that never pings, a ping
    // gone by read as still to come, or the reminder's own day lost.
    @Test func aRowsQuietLine() throws {
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        let line = { (r: ReminderItem) in ReminderWords.rowLine(r, today: "2026-12-14", now: tenAM) }
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        #expect(line(gym) == ("Pings 6 PM", true))
        let card = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00")])
        #expect(line(card) == ("Pinged 9 AM · for Sun", true))
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00"), ("2026-12-18", "09:00")])
        #expect(line(photos) == ("Pings Fri 9 AM · for Sun", true))
        let plants = reminder(day: "2026-12-14", pings: [])
        #expect(line(plants) == ("Today", false))
        // Tim, 2026-12-22: one with no day is in the tray every day, its grey line saying so.
        #expect(line(reminder(day: nil, pings: [])) == ("No day", false))
        // Ticked at 10 AM: its 6 PM ping won't come. Break: "Pings 6 PM" under Done.
        var ticked = gym
        ticked.done = true
        #expect(line(ticked) == ("Today", false))
    }

    // Spec 4: ticking one with a ping still to come asks "It still pings you Fri at 9 AM" and sends nothing; Keep the ping
    // leaves it as it is. Break: the tick marking it done at once, so Friday's ping never comes.
    @Test func tickingWithAPingToComeAsksFirst() async throws {
        let photos = reminder(day: "2026-12-20", pings: [("2026-12-14", "09:00"), ("2026-12-18", "09:00")])
        let (store, server) = await store(with: [photos], then: [])
        let tenAM = try #require(ReminderWords.moment(.init(day: "2026-12-14", time: "10:00")))
        #expect(store.tick(photos, now: tenAM) == false)
        guard case .keepReminder(_, let ping) = store.sheet else {
            Issue.record("no question")
            return
        }
        #expect(KeepReminderSheet.words(ping, today: "2026-12-14") == "Fri 9 AM")
        #expect(server.requests.count == 1)
    }

    // The question names a ping as the tray's row does: 1 AM on Tuesday is still Monday's Nudge day, so "1 AM". Break:
    // the question comparing calendar days, asking about "tomorrow at 1 AM" while the row says "1 AM".
    @Test func theQuestionNamesAPingAfterMidnightAsTheRowDoes() {
        let late = ReminderItem.Ping(day: "2026-12-15", time: "01:00")
        #expect(KeepReminderSheet.words(late, today: "2026-12-14") == "1 AM")
        // Saturday 1 AM is still Friday's day, as the row would say.
        #expect(KeepReminderSheet.words(.init(day: "2026-12-19", time: "01:00"), today: "2026-12-14") == "Fri 1 AM")
        #expect(
            KeepReminderSheet.words(.init(day: "2026-12-15", time: "09:00"), today: "2026-12-14") == "tomorrow at 9 AM")
    }

    // The sheet's title says why it came up: "It still pings you …", with the time as the tray's row has it. Worked
    // examples from the spec (Tim, 2026-12-22): today, tomorrow, within the week, beyond, and 1 AM as the day before.
    // Break: a day word dropped or "at" missing, or a ping after midnight named for the calendar day.
    @Test func theTitleSaysWhenItPings() {
        let today = "2026-12-14"
        func when(_ day: String, _ time: String) -> String {
            KeepReminderSheet.when(.init(day: day, time: time), today: today)
        }
        #expect(when("2026-12-14", "18:00") == "at 6 PM")
        #expect(when("2026-12-15", "09:00") == "tomorrow at 9 AM")
        #expect(when("2026-12-19", "09:00") == "Sat at 9 AM")
        #expect(when("2026-12-28", "09:00") == "Mon Dec 28 at 9 AM")
        // 1 AM Tuesday belongs to Monday's Nudge day (today); 1 AM Saturday to Friday's.
        #expect(when("2026-12-15", "01:00") == "at 1 AM")
        #expect(when("2026-12-19", "01:00") == "Fri at 1 AM")
    }

    // From /code-review: a time moved to another day in the row says "Moved to Thu 9 AM" only once it's saved; one that
    // couldn't be saved says so, and nothing about moving. Break: the Moved to pill shown over "Couldn't save".
    @Test func movedToShowsOnlyOnceSaved() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        let moved = TodayStore.Pill.Kind.note("Moved to Thu 9 AM", detail: "Gym")
        let thursday = [ReminderItem.Ping(day: "2026-12-17", time: "09:00")]
        let (offline, _) = await store(with: [gym], then: [.offline, .offline, .offline])
        let changing = Task { await offline.changeInRow(gym, saved: moved) { $0.pings = thursday } }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        // The pencil's card doesn't open on a change that isn't saved.
        #expect(await changing.value == false)
        #expect(offline.pill?.kind == .couldntSave)

        let (online, _) = await store(
            with: [gym],
            then: [
                Self.answer(done: false, pings: #"{"day":"2026-12-17","time":"09:00","sent":false}"#), Self.today([]),
            ])
        // Saved with a ping, it asks to send notifications. Break: a first ping added from the row never rings.
        var asked = 0
        let ask = { asked += 1 }
        #expect(await online.changeInRow(gym, saved: moved, askPush: ask) { $0.pings = thursday })
        #expect(online.pill?.kind == moved)
        #expect(asked == 1)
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
    // which, and the row stays as it says. One that got no answer at all goes back. Break: the row put back after the
    // read, so a saved tick shows still to do.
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
        #expect(offline.board?.reminders.map(\.done) == [false])
    }

    // From /code-review: brought back while its tick is still being saved, nothing is sent, so the server never gets
    // the un-tick first; once the tick is in, it's done with its Done pill. Break: the not-done sent alongside the
    // done (done on the server, not done on the phone), or the Done pill showing after the un-tick.
    @Test func bringingOneBackWaitsForItsTick() async throws {
        let gym = reminder(day: "2026-12-14", pings: [("2026-12-14", "18:00")])
        var done = gym
        done.done = true
        // The last two are for a not-done sent too soon, so the test fails rather than waits for an answer.
        let (store, server) = await store(
            with: [gym],
            then: [.offline, Self.answer(done: true), Self.today([done]), Self.answer(done: false), Self.today([gym])])
        let ticking = Task { await store.markDone(gym) }
        await clock.waitForSleepers()
        #expect(await store.notDone(done) == false)
        clock.advance(by: .seconds(1))
        await ticking.value
        #expect(!server.requests.contains { $0.path == "/v1/reminders/r1/not-done" })
        #expect(store.board?.reminders.map(\.done) == [true])
        #expect(store.pill?.kind == .note("Done", detail: "Gym"))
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

    private func reminder(day: String?, pings: [(String, String)], daysLate: Int? = nil) -> ReminderItem {
        ReminderItem(
            id: "r1", friendId: nil, what: "Gym", details: "", happensOn: nil, day: day,
            pings: pings.map { .init(day: $0.0, time: $0.1) }, daysLate: daysLate)
    }

    private func store(with reminders: [ReminderItem], then answers: [FakeServer.Answer]) async -> (
        TodayStore, FakeServer
    ) {
        let server = FakeServer([Self.today(reminders)] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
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

    private static func answer(done: Bool, pings: String = "") -> FakeServer.Answer {
        .json(
            .ok,
            #"{"id":"r1","friendId":null,"what":"Gym","details":"","happensOn":null,"day":"2026-12-14","#
                + #""pings":[\#(pings)],"promiseId":null,"on":true,"done":\#(done)}"#)
    }

    private func json(_ body: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
    }
}

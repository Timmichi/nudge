import Foundation
import Testing

@testable import Nudge

/// A promise's Remind me row (specs/012-reminders, spec 7; frame `Sheet/regular · remind me`): the bell on its bubble,
/// the switch and the pings, each saved at once.
@MainActor struct PromiseRemindMeTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// Today with "Dinner with Sam" at 7 PM, its reminder on or off, pinging at 6 PM. A year ahead, so its pings are
    /// still to come.
    private static func today(on: Bool) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2027-12-18","name":"Fri","bubbles":[{"#
                + #""id":"p1","kind":"promise","nudgeType":null,"text":"Dinner","details":"","countsAs":"meet_up","#
                + #""stars":80,"day":"2027-12-18","time":"19:00","state":"open","label":"Promise · 7 PM","line":null,"#
                + #""place":null,"firstDay":"2027-12-18","keptYourWord":true,"bonusStars":40,"#
                + #""makesUpForBubbleId":null,"friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"#
                + #""reminder":{"id":"r1","friendId":"sam","what":"Dinner","details":"","happensOn":"2027-12-18","#
                + #""day":"2027-12-18","pings":[{"day":"2027-12-17","time":"21:00","sent":true},"#
                + #"{"day":"2027-12-18","time":"18:00","sent":false}],"promiseId":"p1","on":\#(on),"done":false}}],"#
                + #""friends":[],"done":0,"total":1}]}"#)
    }

    private func store(_ answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        let transport = FakeServer(answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        return (store, transport)
    }

    // Spec 7: "Dinner with Noah, Fri 7 PM" pings Fri 6 PM, and its bubble shows a small bell while Remind me is on.
    // Break: the bell never showing, or still showing once Remind me is switched off.
    @Test func theBellShowsWhileRemindMeIsOn() async throws {
        let (on, _) = await store([Self.today(on: true)])
        let promise = try #require(on.board?.days.first?.open.first?.promise)
        #expect(promise.reminds)
        #expect(PromiseRemindMe.toCome(try #require(promise.reminder)) == [.init(day: "2027-12-18", time: "18:00")])
        let (off, _) = await store([Self.today(on: false)])
        #expect(off.board?.days.first?.open.first?.promise?.reminds == false)
    }

    // Spec 7 and plan.md "Routes": the switch sends `on` to the promise's reminder, and a changed ping replaces the
    // pings still to come, the sent one kept by the server. Break: the switch sent to another reminder or as a full
    // change, a ping change that sends the sent ping back (refused as past_ping), or a refused switch read as saved
    // (the row would stay on while the server keeps it off).
    @Test func theSwitchAndThePingsSaveAtOnce() async throws {
        let reminder =
            #"{"id":"r1","friendId":"sam","what":"Dinner","details":"","happensOn":"2027-12-18","day":"2027-12-18","#
            + #""pings":[],"promiseId":"p1","on":false,"done":false}"#
        let (store, transport) = await store([
            Self.today(on: true), .json(.ok, reminder), Self.today(on: false), .json(.ok, reminder),
            Self.today(on: true), .json(.badRequest, #"{"error":"no_ping"}"#), Self.today(on: false),
        ])
        let saved = try #require(store.board?.days.first?.open.first?.promise?.reminder)
        #expect(await store.switchReminder(saved, on: false, of: "p1")?.on == false)
        #expect(await store.changePings(saved, to: [.init(day: "2027-12-18", time: "17:30")], of: "p1") != nil)
        #expect(await store.switchReminder(saved, on: true, of: "p1") == nil)
        #expect(
            store.pill?.kind
                == .note("Couldn't save that", detail: "Every reminder time has passed. Add a later one first."))
        let patches = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/reminders/r1" }
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.1.utf8)) as? [String: AnyHashable] }
        #expect(patches.count == 3)
        #expect(patches.first?.count == 1 && patches.first?["on"] as? Bool == false)
        #expect(patches.dropFirst().first?["pings"] as? [[String: String]] == [["day": "2027-12-18", "time": "17:30"]])
    }

    // Spec 7: done early with a ping still to come asks "It still pings you at 6 PM" (Keep the ping, Mark it done too);
    // done after its last ping, or with Remind me off, asks nothing. Break: the question never asked, so the 6 PM ping
    // comes about a dinner already had, or asked when no ping is left.
    @Test func doneEarlyAsksAboutTheReminder() async throws {
        let kept = Self.kept
        let fivePM = try #require(ReminderWords.moment(.init(day: "2027-12-18", time: "17:00")))
        let sevenPM = try #require(ReminderWords.moment(.init(day: "2027-12-18", time: "19:00")))

        let (early, _) = await store([Self.today(on: true), kept, Self.today(on: true)])
        await early.keep(try #require(early.board?.days.first?.open.first?.promise), now: fivePM)
        guard case .keepReminder(let reminder, let ping, promiseId: "p1") = early.sheet else {
            Issue.record("no question")
            return
        }
        #expect(reminder.id == "r1")
        #expect(KeepReminderSheet.words(ping, today: "2027-12-18") == "6 PM")

        let (late, _) = await store([Self.today(on: true), kept, Self.today(on: true)])
        await late.keep(try #require(late.board?.days.first?.open.first?.promise), now: sevenPM)
        #expect(late.sheet?.id == nil)
        let (off, _) = await store([Self.today(on: false), kept, Self.today(on: false)])
        await off.keep(try #require(off.board?.days.first?.open.first?.promise), now: fivePM)
        #expect(off.sheet?.id == nil)
    }

    // Review: with a sheet already up (We met up's "Anything to remember?") the question waits for it to
    // close; "Mark it done too" leaves the promise's Done pill and its Undo, and that Undo brings the reminder back
    // too. It says it's done with its promise, so the tray doesn't list it under Done, where it never was (from
    // /code-review). Break: the question dropped when a sheet is up, the promise's Undo replaced, Undo leaving the 6 PM
    // ping off for a promise that's open again, or the reminder showing under the tray's Done.
    @Test func theQuestionWaitsAndUndoBringsTheReminderBack() async throws {
        let reminderJSON =
            #"{"id":"r1","friendId":"sam","what":"Dinner","details":"","happensOn":"2027-12-18","day":"2027-12-18","#
            + #""pings":[],"promiseId":"p1","on":true,"done":true}"#
        let (store, transport) = await store([
            Self.today(on: true), Self.kept, Self.today(on: true), .json(.ok, reminderJSON), Self.today(on: true),
            .json(.ok, Self.undone), Self.today(on: true), .json(.ok, reminderJSON), Self.today(on: true),
        ])
        let fivePM = try #require(ReminderWords.moment(.init(day: "2027-12-18", time: "17:00")))
        store.sheet = .streak
        await store.keep(try #require(store.board?.days.first?.open.first?.promise), now: fivePM)
        #expect(store.sheet?.id == "streak")
        store.sheet = nil
        guard case .keepReminder(let reminder, _, promiseId: "p1") = store.sheet else {
            Issue.record("no question after the sheet closed")
            return
        }
        store.sheet = nil
        await store.markDone(reminder, of: "p1")
        let undo = try #require(store.pill?.undo)
        #expect(undo.bubbleId == "p1")
        await store.undo(undo)
        let done = zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/reminders/r1/done" }?.1
        #expect(await eventually { transport.requests.contains { $0.path == "/v1/reminders/r1/undo" } })
        let undone = zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/reminders/r1/undo" }?.1
        let actionId = try #require(undone?.components(separatedBy: "\"").dropFirst(3).first)
        #expect(done?.contains(actionId) == true)
        #expect(done?.replacingOccurrences(of: " ", with: "").contains(#""withPromise":true"#) == true)
    }

    // Review: Undo on the promise tapped before "Mark it done too" is saved (a slow network, or a Try again later)
    // still brings the reminder back, once its done lands. Break: the reminder left done, with its 6 PM ping off, for
    // a promise that's open again.
    @Test func undoBeforeTheReminderIsSavedStillBringsItBack() async throws {
        let reminderJSON =
            #"{"id":"r1","friendId":"sam","what":"Dinner","details":"","happensOn":"2027-12-18","day":"2027-12-18","#
            + #""pings":[],"promiseId":"p1","on":true,"done":true}"#
        let held = FakeServer.Held(.json(.ok, reminderJSON))
        let (store, transport) = await store([
            Self.today(on: true), Self.kept, Self.today(on: true), .held(held), .json(.ok, Self.undone),
            Self.today(on: true), Self.today(on: true), .json(.ok, reminderJSON), Self.today(on: true),
        ])
        let fivePM = try #require(ReminderWords.moment(.init(day: "2027-12-18", time: "17:00")))
        await store.keep(try #require(store.board?.days.first?.open.first?.promise), now: fivePM)
        guard case .keepReminder(let reminder, _, promiseId: "p1") = store.sheet else {
            Issue.record("no question after keeping it")
            return
        }
        store.sheet = nil
        let undo = try #require(store.pill?.undo)
        let marking = Task { await store.markDone(reminder, of: "p1") }
        await held.sent()
        await store.undo(undo)
        held.release()
        await marking.value
        #expect(await eventually { transport.requests.contains { $0.path == "/v1/reminders/r1/undo" } })
    }

    // Review: "Mark it done too" that couldn't get through, then Undo on the promise: Try again never sends the done,
    // since by then the reminder's own undo (10 seconds) would be too late. Break: Try again marking the reminder
    // done, its 6 PM ping off, for a promise that's open again.
    @Test func undoBeforeTryAgainNeverMarksTheReminderDone() async throws {
        let clock = ManualClock()
        let transport = FakeServer([
            Self.today(on: true), Self.kept, Self.today(on: true), .offline, .offline, .offline,
            .json(.ok, Self.undone), Self.today(on: true),
        ])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        let fivePM = try #require(ReminderWords.moment(.init(day: "2027-12-18", time: "17:00")))
        await store.keep(try #require(store.board?.days.first?.open.first?.promise), now: fivePM)
        guard case .keepReminder(let reminder, _, promiseId: "p1") = store.sheet else {
            Issue.record("no question after keeping it")
            return
        }
        store.sheet = nil
        let undo = try #require(store.pill?.undo)
        let marking = Task { await store.markDone(reminder, of: "p1") }
        // The quiet retries wait a second each; the promise's "Done · Undo" pill waits longer.
        for _ in 0..<2 {
            await clock.waitForSleepers(dueWithin: .seconds(1))
            clock.advance(by: .seconds(1))
        }
        await marking.value
        await store.undo(undo)
        transport.answers = [
            .json(
                .ok,
                #"{"id":"r1","friendId":"sam","what":"Dinner","details":"","happensOn":"2027-12-18","#
                    + #""day":"2027-12-18","pings":[],"promiseId":"p1","on":true,"done":true}"#),
            Self.today(on: true),
        ]
        await store.tryAgain()
        #expect(transport.requests.filter { $0.path == "/v1/reminders/r1/done" }.count == 3)
    }

    /// The promise as Undo answers it: open again.
    private static let undone =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner","details":"","countsAs":"meet_up","stars":80,"#
        + #""day":"2027-12-18","time":"19:00","state":"open","label":"Promise · 7 PM","line":null,"place":null,"#
        + #""firstDay":"2027-12-18","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}"#

    private static let kept = FakeServer.Answer.json(
        .ok,
        #"{"bubble":{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner","details":"","#
            + #""countsAs":"meet_up","stars":80,"day":"2027-12-18","time":"19:00","state":"done","label":"Promise","#
            + #""line":null,"place":null,"firstDay":"2027-12-18","keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[]},"stars":{"kind":80,"keptYourWord":0},"starTotal":80,"#
            + #""changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)

    // Spec 7 (Tim, 2026-12-20, option c): after a move the card says where the reminder went, "Reminder moved to
    // Sat 6 PM", and "Keep the old time" puts back the old pings still to come; nothing to say before the server has
    // moved them, with Remind me off, or when every old time has passed. Break: the line naming the old time, offering
    // to put back a time already gone (refused as past_ping), or showing before the move is saved.
    @Test func aMoveSaysWhereTheReminderWent() throws {
        let friday = ReminderItem.Ping(day: "2027-12-17", time: "18:00")
        let saturday = ReminderItem.Ping(day: "2027-12-18", time: "18:00")
        let reminder = { (pings: [ReminderItem.Ping], on: Bool) in
            ReminderItem(
                id: "r1", friendId: "sam", what: "Dinner", details: "", happensOn: "2027-12-18", day: "2027-12-18",
                pings: pings, on: on)
        }
        let now = try #require(ReminderWords.moment(.init(day: "2027-12-14", time: "10:00")))
        let moved = PromiseRemindMe.moved(from: [friday], to: reminder([saturday], true), today: "2027-12-14", now: now)
        #expect(moved?.to == "Sat 6 PM")
        #expect(moved?.back == [friday])
        #expect(
            PromiseRemindMe.moved(from: [friday], to: reminder([friday], true), today: "2027-12-14", now: now) == nil)
        #expect(
            PromiseRemindMe.moved(from: [friday], to: reminder([saturday], false), today: "2027-12-14", now: now) == nil
        )
        let fridayNight = try #require(ReminderWords.moment(.init(day: "2027-12-17", time: "20:00")))
        #expect(
            PromiseRemindMe.moved(from: [friday], to: reminder([saturday], true), today: "2027-12-17", now: fridayNight)
                == nil)
    }

    // Spec 7: the server moves the pings with the promise, and the move's answer carries them; the card reads them
    // from there, so a promise moved past Today's 7 days shows them too; an Undo of the move drops that copy. Break:
    // the card keeping the old pings after a move (and "Keep the old time" never showing), or the moved ones after
    // its Undo.
    @Test func aMoveKeepsTheRemindersNewPings() async throws {
        let answer =
            #"{"changeId":"change-1","bubble":{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner","#
            + #""details":"","countsAs":"meet_up","stars":80,"day":"2028-01-20","time":"19:00","state":"open","#
            + #""label":"Promise · 7 PM","line":null,"place":null,"firstDay":"2027-12-18","keptYourWord":false,"#
            + #""bonusStars":40,"makesUpForBubbleId":null,"friends":[],"reminder":{"id":"r1","friendId":"sam","#
            + #""what":"Dinner","details":"","happensOn":"2028-01-20","day":"2028-01-20","#
            + #""pings":[{"day":"2028-01-20","time":"18:00","sent":false}],"promiseId":"p1","on":true,"done":false}}}"#
        let (store, _) = await store([
            Self.today(on: true), .json(.ok, answer), Self.today(on: true), .json(.ok, Self.undone),
            Self.today(on: true),
        ])
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        var moved = PromiseCalls.Fields(promise)
        moved.day = "2028-01-20"
        _ = await store.changePromise("p1", actionId: "a1", from: PromiseCalls.Fields(promise), to: moved)
        #expect(store.promiseReminders["p1"]?.pings == [.init(day: "2028-01-20", time: "18:00")])
        // Saved · Undo: the server puts the old pings back, so the move's copy goes.
        _ = await store.undoMove("p1", changeId: "change-1")
        #expect(store.promiseReminders["p1"] == nil)
    }

    // The ping page changes the ping that was tapped, by value: the list can change while the page is open (a ping
    // sent meanwhile). Break: taking off whichever ping is now at the tapped place, or keeping a time twice.
    @Test func thePingPageChangesThePingTapped() {
        let six = ReminderItem.Ping(day: "2027-12-18", time: "18:00")
        let halfPast = ReminderItem.Ping(day: "2027-12-18", time: "18:30")
        let five = ReminderItem.Ping(day: "2027-12-18", time: "17:00")
        #expect(PromiseRemindMe.pings([halfPast], replacing: six, with: nil) == [halfPast])
        #expect(PromiseRemindMe.pings([six, halfPast], replacing: halfPast, with: five) == [five, six])
        #expect(PromiseRemindMe.pings([six], replacing: nil, with: six) == [six])
    }

    // The row reads Today's copy while the promise is on Today (read again after every save), and what the card last
    // saved only past Today's 7 days. Break: the card's saved copy winning over Today's newer one (a ping sent, a
    // change made elsewhere), so a sent ping shows as still to come and the next change sends an old `was` and pings
    // list; or a promise moved past Today's 7 days showing the copy it opened with, not what the card saved.
    @Test func theRowShowsTheNewestCopy() async throws {
        let (store, _) = await store([Self.today(on: true)])
        let onToday = try #require(store.board?.days.first?.open.first?.promise)
        let opened = try #require(onToday.reminder)
        let saved = ReminderItem(
            id: "r1", friendId: "sam", what: "Dinner", details: "", happensOn: "2027-12-18", day: "2027-12-18",
            pings: [.init(day: "2027-12-18", time: "17:00")])
        #expect(PromiseRemindMe.shown(onToday: onToday, saved: saved, opened: onToday) == opened)
        #expect(PromiseRemindMe.shown(onToday: nil, saved: saved, opened: onToday) == saved)
        #expect(PromiseRemindMe.shown(onToday: nil, saved: nil, opened: onToday) == opened)
    }

    // The frame's row: "6 PM" on the promise's own day, "Sat 9 AM" another day. Break: a ping on another day shown
    // with no day, so it reads as the promise's day.
    @Test func aPingNamesItsDayUnlessItIsThePromisesDay() {
        let today = "2026-12-14"
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-19", time: "18:00"), day: "2026-12-19", today: today) == "6 PM")
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-19", time: "09:00"), day: "2026-12-26", today: today)
                == "Sat 9 AM")
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-15", time: "09:00"), day: "2026-12-26", today: today)
                == "Tomorrow 9 AM")
    }
}

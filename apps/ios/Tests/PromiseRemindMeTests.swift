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
                == .note(
                    "Couldn't save that", detail: "Every reminder time has passed. Add a later one first.",
                    sentence: true))
        let patches = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/reminders/r1" }
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.1.utf8)) as? [String: AnyHashable] }
        #expect(patches.count == 3)
        #expect(patches.first?.count == 1 && patches.first?["on"] as? Bool == false)
        #expect(patches.dropFirst().first?["pings"] as? [[String: String]] == [["day": "2027-12-18", "time": "17:30"]])
    }

    // Spec 7 (Tim, 2026-12-22): a promise's pings are notifications on it, so done early with a ping still to come
    // asks nothing and sends nothing about its reminder: the server stops the pings with the keep. Break: the old
    // "Keep your reminder for 6 PM?" back, or a reminder call of its own.
    @Test func doneEarlyAsksNothing() async throws {
        let (store, transport) = await store([Self.today(on: true), Self.kept, Self.today(on: true)])
        await store.keep(try #require(store.board?.days.first?.open.first?.promise))
        #expect(store.sheet?.id == nil)
        #expect(!transport.requests.contains { $0.path?.hasPrefix("/v1/reminders") == true })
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

    // The frame's row: "6 PM" on the promise's own day, "Sat 9 AM" another day, with its date too when it's the
    // same weekday as the promise. Break: a ping on another day shown with no day, so it reads as the promise's day.
    @Test func aPingNamesItsDayUnlessItIsThePromisesDay() {
        let today = "2026-12-14"
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-19", time: "18:00"), day: "2026-12-19", today: today) == "6 PM")
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-19", time: "09:00"), day: "2026-12-24", today: today)
                == "Sat 9 AM")
        // For a promise on Tue, Jan 5. Break: "Tue 9 AM" for Dec 29, which reads as the promise's own day.
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-29", time: "09:00"), day: "2027-01-05", today: "2026-12-26")
                == "Tue, Dec 29 at 9 AM")
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-15", time: "09:00"), day: "2026-12-26", today: today)
                == "Tomorrow 9 AM")
        // At 1 AM on Tuesday today is still Monday. Break: "Tomorrow 2 AM" for a ping an hour away.
        #expect(
            ReminderWords.onPromise(.init(day: "2026-12-15", time: "02:00"), day: "2026-12-14", today: today)
                == "Tue 2 AM")
    }
}

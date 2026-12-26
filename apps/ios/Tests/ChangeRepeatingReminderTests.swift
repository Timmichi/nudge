import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a reminder that repeats, on its row in Today's tray or its card (specs/016-repeats, rule 7), against a fake
/// server. Monday Dec 22 2036. Its repeat pings at 7 AM too, a ping this date no longer has.
@MainActor struct ChangeRepeatingReminderTests {
    private let clock = ManualClock()
    private static let today = "2036-12-22"

    enum Place { case row, card }

    // Rule 7: a new ping time is every date's, with nothing asked, also once today's ping has rung. Break: today's day
    // sent along, which the server refuses for one date of a repeat ("one_date"), a 9 AM that can't be changed at 10 AM,
    // or the 7 AM ping lost because this date doesn't have it.
    @Test(arguments: [(Place.row, false), (.row, true), (.card, false), (.card, true)])
    func aNewPingTimeIsEveryDates(_ place: Place, rang: Bool) async throws {
        let (store, server) = try await store(rang: rang, then: [Self.rule, Self.rule, Self.board(rang: rang)])
        let row = try #require(store.board?.reminders.first)
        switch place {
        case .row:
            let now = try #require(ReminderWords.moment(.init(day: Self.today, time: rang ? "10:00" : "06:00")))
            var due = DuePicking(row, today: Self.today, now: now)
            due.open(0, now: now)
            due.ping?.time = "20:00"
            due.keepPing(now: now)
            #expect(await store.changeDue(due) {})
            #expect(store.pill?.kind == .note("Reminder changed", detail: "Take vitamins"))
            #expect(store.pill?.undo == nil)
        case .card:
            // As the card sends it: its day, though it's the one it had.
            let fields = ReminderDraft(
                what: row.what, details: "", friendId: nil, happensOn: Self.today,
                pings: [.init(day: Self.today, time: "20:00")])
            guard case .saved = await store.sendChange(row, to: fields) else {
                Issue.record("not saved")
                return
            }
        }
        #expect(
            server.changes == [
                #"PATCH /v1/regulars/g1 {"text":"Take vitamins"}"#,
                #"PATCH /v1/regulars/g1 {"remind":{"on":true,"pings":[{"daysBefore":0,"time":"07:00"},{"daysBefore":0,"time":"20:00"}]}}"#,
            ])
    }

    // A ping you took off after it rang is still on today's date, and stays off the others. The answer has the new ping,
    // so the phone can ask to send notifications. Break: 6 AM back every day, or a first ping that never rings.
    @Test func aPingTakenOffStaysOff() async throws {
        let (store, server) = try await store(then: [Self.rule, Self.rule])
        var row = try #require(store.board?.reminders.first)
        row.pings = [.init(day: Self.today, time: "06:00", sent: true)]
        var due = DuePicking(row, today: Self.today)
        due.open(nil)
        due.ping?.time = "20:00"
        due.keepPing()
        var fields = ReminderDraft(what: row.what, happensOn: row.day)
        due.save(to: &fields)
        guard case .saved(let saved) = await store.sendChange(row, to: fields) else {
            Issue.record("not saved")
            return
        }
        #expect(
            server.changes.last
                == #"PATCH /v1/regulars/g1 {"remind":{"on":true,"pings":[{"daysBefore":0,"time":"07:00"},{"daysBefore":0,"time":"09:00"},{"daysBefore":0,"time":"20:00"}]}}"#
        )
        #expect(saved.pings.contains(.init(day: Self.today, time: "20:00")))
    }

    // The day saves and the rest doesn't: Today shows the day it has now. Break: an error on the card, and Today still
    // on the old day once you close it.
    @Test func aDayThatSavedAloneShows() async throws {
        let gone = FakeServer.Answer.json(.notFound, #"{"error":"not_found"}"#)
        let (store, _) = try await store(then: [Self.moved, gone, Self.board(day: "2036-12-24")])
        let row = try #require(store.board?.reminders.first)
        let fields = ReminderDraft(
            what: row.what, friendId: "sam", happensOn: "2036-12-24", pings: [.init(day: "2036-12-24", time: "09:00")])
        guard case .refused = await store.sendChange(row, to: fields) else {
            Issue.record("not refused")
            return
        }
        #expect(store.board?.reminders.first?.day == "2036-12-24")
    }

    // Rule 7: words, details and who it's for go to the repeat, each alone. Break: changed for this date only, so
    // tomorrow's still says the old words.
    @Test func wordsDetailsAndTheFriendAreEveryDates() async throws {
        let (store, server) = try await store(
            then: [Self.rule, Self.board(), Self.rule, Self.board(), Self.rule, Self.board()])
        let row = try #require(store.board?.reminders.first)
        #expect(await store.changeWords(row, from: row.what, to: "Take vitamins and iron"))
        #expect(await store.changeInRow(row) { $0.details = "With food" })
        #expect(await store.changeInRow(row) { $0.friendId = "mom" })
        #expect(
            server.changes == [
                #"PATCH /v1/regulars/g1 {"text":"Take vitamins and iron"}"#,
                #"PATCH /v1/regulars/g1 {"details":"With food"}"#,
                #"PATCH /v1/regulars/g1 {"friendIds":["mom"]}"#,
            ])
    }

    // Rule 7: only the day is this date's own, and its pings go with it on the server. Break: the repeat's pings
    // rewritten by a move, or a move with no Undo.
    @Test func aNewDayMovesOnlyThisDate() async throws {
        let (store, server) = try await store(rang: true, then: [Self.moved, Self.board(rang: true)])
        let row = try #require(store.board?.reminders.first)
        var due = DuePicking(row, today: Self.today)
        due.pick("2036-12-24")
        #expect(await store.changeDue(due) {})
        #expect(server.changes == [#"POST /v1/reminders/r1/new-day {"day":"2036-12-24"}"#])
        #expect(
            store.pill?.kind
                == .note("Moved to Wed, Dec 24", detail: "Pings you Wed at 9 AM", sentence: true))
        #expect(store.pill?.undo?.reminder == .moved)
    }

    // A new day and a new ping at once: the day first, so the server counts the pings from it. The change to the repeat
    // ends the move's Undo there. Break: "a day before" counted from the old day, or an Undo that can only be refused.
    @Test func aNewDayAndPingGoInThatOrder() async throws {
        let (store, server) = try await store(then: [Self.moved, Self.rule, Self.rule, Self.board()])
        let row = try #require(store.board?.reminders.first)
        var due = DuePicking(row, today: Self.today)
        due.pick("2036-12-24")
        due.open(0)
        due.ping?.choose(.dayBefore, day: "2036-12-24")
        due.keepPing()
        #expect(await store.changeDue(due) {})
        #expect(
            server.changes == [
                #"POST /v1/reminders/r1/new-day {"day":"2036-12-24"}"#,
                #"PATCH /v1/regulars/g1 {"text":"Take vitamins"}"#,
                #"PATCH /v1/regulars/g1 {"remind":{"on":true,"pings":[{"daysBefore":1,"time":"09:00"},{"daysBefore":0,"time":"07:00"}]}}"#,
            ])
        #expect(store.pill?.undo == nil)
    }

    // A day another of its dates is on, and a ping a repeat can't hold, are refused in words. Break: "Couldn't save ·
    // Try again", which can never work.
    @Test func whatARepeatCantDoIsSaid() async throws {
        let taken = FakeServer.Answer.json(.badRequest, #"{"error":"same_rule_day"}"#)
        let (store, server) = try await store(then: [taken, Self.board()])
        let row = try #require(store.board?.reminders.first)
        var due = DuePicking(row, today: Self.today)
        due.pick("2036-12-24")
        #expect(await store.changeDue(due) {} == false)
        #expect(
            store.pill?.kind
                == .note(
                    "Couldn't save that", detail: "Another date of it is on that day. Pick another.", sentence: true))
        let fields = ReminderDraft(
            what: row.what, details: "", friendId: nil, happensOn: Self.today,
            pings: [.init(day: "2036-12-10", time: "09:00")])
        guard case .refused(let reason) = await store.sendChange(row, to: fields) else {
            Issue.record("not refused")
            return
        }
        #expect(
            ReminderCalls.why(reason)
                == "It can only remind you on its day or up to 7 days before. Pick another time.")
        #expect(server.changes.count == 1)
    }

    private func store(rang: Bool = false, then answers: [FakeServer.Answer]) async throws -> (TodayStore, FakeServer) {
        await StopRepeatingTests.store(Self.board(rang: rang), then: answers, clock: clock)
    }

    /// The repeat as a change answers it, with the pings it had: 7 AM and 9 AM.
    private static let rule = FakeServer.Answer.json(
        .ok,
        #"{"regular":{"id":"g1","friendIds":[],"text":"Take vitamins","details":"","countsAs":null,"place":null,"#
            + #""time":null,"repeat":{"every":"day","interval":1,"startsOn":"2036-12-20"},"words":"Every day","#
            + #""next":"2036-12-23","remind":{"on":true,"pings":[{"daysBefore":0,"time":"07:00"},"#
            + #"{"daysBefore":0,"time":"09:00"}]},"endedAt":null,"recent":null},"dates":[]}"#)

    private static let moved = FakeServer.Answer.json(.ok, vitamins(day: "2036-12-24", rang: false))

    private static func vitamins(day: String, rang: Bool) -> String {
        #"{"id":"r1","friendId":null,"what":"Take vitamins","details":"","happensOn":null,"day":"\#(day)","#
            + #""pings":[{"day":"\#(day)","time":"09:00","sent":\#(rang)}],"promiseId":null,"on":true,"daysLate":null,"#
            + #""repeat":{"words":"Every day","regularId":"g1"},"done":false}"#
    }

    private static func board(day: String = today, rang: Bool = false) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(today)","name":"Mon","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[\#(vitamins(day: day, rang: rang))]}"#)
    }
}

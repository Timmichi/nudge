import Foundation
import Testing

@testable import Nudge

/// Remind me changed on a date of a promise that repeats (specs/016-repeats, rule 11): Gym with Priya at 6 PM on
/// Dec 28, reminded at 5 PM. Years ahead, as only pings still to come are sent.
@MainActor struct RepeatRemindMeTests {
    private let clock = ManualClock()
    private static let day = "2036-12-28"
    private static let reminder =
        #"{"id":"rem1","friendId":"priya","what":"Gym","details":"","happensOn":"2036-12-28","day":"2036-12-28","#
        + #""pings":[{"day":"2036-12-28","time":"17:00","sent":false}],"promiseId":"p1","on":true,"done":false}"#
    private static let gym = StopRepeatingTests.gym("p1", day).replacingOccurrences(
        of: #""friend":null"#, with: #""friend":null,"reminder":\#(reminder)"#)
    private static let board = StopRepeatingTests.today([], later: [gym], days: ("2036-12-22", day))
    /// The repeat as a change answers it: its own ping, an hour before.
    private static let rule = FakeServer.Answer.json(
        .ok,
        StopRepeatingTests.regular.replacingOccurrences(
            of: #""pings":null"#, with: #""pings":[{"daysBefore":0,"time":"17:00"}]"#))
    private static let reminderSaved = saved(on: true)
    private static func saved(on: Bool) -> FakeServer.Answer {
        .json(.ok, reminder.replacingOccurrences(of: #""on":true"#, with: #""on":\#(on)"#))
    }
    private static let dateSaved = FakeServer.Answer.json(.ok, #"{"bubble":\#(gym),"changeId":null}"#)

    private static let atFive = ReminderItem.Ping(day: day, time: "17:00")
    private static let dayBefore = ReminderItem.Ping(day: "2036-12-27", time: "09:00")
    private static let tenDaysBefore = ReminderItem.Ping(day: "2036-12-18", time: "09:00")
    private static let bothSent =
        #"PATCH /v1/reminders/rem1 {"pings":[{"day":"2036-12-27","time":"09:00"},{"day":"2036-12-28","time":"17:00"}]}"#

    /// Opens the card, maybe changes the day or time, then Remind me as the card shows it by then; closes it, and
    /// answers the question if there is one. Answers what was sent.
    private func edit(
        wasOn: Bool = true, on: Bool = true, pings: [ReminderItem.Ping] = [atFive], day: String = day,
        time: String? = "18:00", everyDate: Bool?, _ answers: [FakeServer.Answer]
    ) async throws -> [String] {
        let gym = Self.gym.replacingOccurrences(of: #""on":true"#, with: #""on":\#(wasOn)"#)
        let board = StopRepeatingTests.today([], later: [gym], days: ("2036-12-22", Self.day))
        let (store, server) = await StopRepeatingTests.store(board, then: answers, clock: clock)
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        let reminder = try #require(promise.reminder)
        store.sheet = .card(.edit(promise))
        let edits = store.editing("p1", promise: true, from: .init(promise), repeating: promise)
        var fields = edits.shown
        fields.day = day
        fields.time = time
        fields.remind = RemindChange(reminder, on: on, toCome: pings, from: edits.saved, to: fields)
        edits.change(fields)
        store.sheet = nil
        try await clock.until { store.sheet != nil || store.inPlace["p1"] == nil }
        #expect((store.sheet?.id == "change-repeat-p1") == (everyDate != nil))
        if let everyDate {
            #expect(server.changes.isEmpty)
            store.inPlace["p1"]?.answer(everyDate: everyDate)
            store.sheet = nil
        }
        try await clock.until { store.inPlace["p1"] == nil }
        #expect(store.pill == nil)
        return server.changes
    }

    // "Just Mon Dec 28": this date's own reminder. Break: a time picked for one date sent to every date.
    @Test func justThisOneChangesItsOwnReminder() async throws {
        let pings = try await edit(
            pings: [Self.dayBefore, Self.atFive], everyDate: false, [Self.reminderSaved, Self.board, Self.board])
        #expect(pings == [Self.bothSent])
        let off = try await edit(on: false, everyDate: false, [Self.reminderSaved, Self.board, Self.board])
        #expect(off == [#"PATCH /v1/reminders/rem1 {"on":false}"#])
    }

    // 3:30 PM picked, then its 6 PM taken off, which turns the usual reminder off: yours stays on. Break: 3:30 PM saved
    // and switched off, so it never comes.
    @Test func whatYouPickedStaysOnWithoutATime() async throws {
        let half3 = #"{"pings":[{"day":"2036-12-28","time":"15:30"}]}"#
        let sent = try await edit(
            pings: [.init(day: Self.day, time: "15:30")], time: nil, everyDate: false,
            [Self.dateSaved, Self.board, Self.saved(on: false), Self.reminderSaved, Self.board, Self.board])
        #expect(
            sent == [
                #"PATCH /v1/bubbles/p1 {"remove":["time"]}"#, "PATCH /v1/reminders/rem1 \(half3)",
                #"PATCH /v1/reminders/rem1 {"on":true}"#,
            ])
    }

    // The time you picked went by before the card closed. The server refuses to switch on a reminder with none to come
    // (`no_ping`). Break: "Couldn't save your change" once it was saved.
    @Test func aPickGoneByIsntSwitchedOn() async throws {
        let none = Self.reminder.replacingOccurrences(of: #""on":true"#, with: #""on":false"#)
            .replacingOccurrences(of: #"[{"day":"2036-12-28","time":"17:00","sent":false}]"#, with: "[]")
        let noPing = FakeServer.Answer.json(.badRequest, #"{"error":"no_ping"}"#)
        let (store, server) = await StopRepeatingTests.store(
            Self.board, then: [.json(.ok, none), noPing, Self.board], clock: clock)
        var change = RemindChange(pings: [.init(day: "2020-12-28", time: "12:00")])
        change.on = true
        let opened = try #require(store.board?.days.last?.open.first?.promise?.reminder)
        #expect(await store.changeReminder(of: "p1", to: change, opened) == .saved(changeId: nil))
        #expect(server.changes == [#"PATCH /v1/reminders/rem1 {"pings":[]}"#])
    }

    // "Every Tuesday from now": the pings go counted in days before, with the switch as it is. The switch alone goes
    // with the repeat's own pings, as leaving them out would put the default back. This date's own follows, as the
    // server leaves it alone when the repeat already said so. Break: times picked and then switched off reminding you
    // on every date, or this date still off once you switch it on.
    @Test(arguments: [true, false])
    func everyDateChangesTheRepeats(on: Bool) async throws {
        let pings = try await edit(
            wasOn: on, on: on, pings: [Self.dayBefore, Self.atFive], everyDate: true,
            [Self.rule, Self.board, Self.saved(on: on), Self.board, Self.board])
        #expect(
            pings == [
                #"PATCH /v1/regulars/r1 {"remind":{"on":\#(on),"pings":[{"daysBefore":1,"time":"09:00"},{"daysBefore":0,"time":"17:00"}]}}"#,
                Self.bothSent,
            ])
        let switched = try await edit(
            wasOn: !on, on: on, everyDate: true,
            [Self.rule, Self.rule, Self.board, Self.reminderSaved, Self.board, Self.board])
        #expect(
            switched == [
                "PATCH /v1/regulars/r1 {}",
                #"PATCH /v1/regulars/r1 {"remind":{"on":\#(on),"pings":[{"daysBefore":0,"time":"17:00"}]}}"#,
                #"PATCH /v1/reminders/rem1 {"on":\#(on)}"#,
            ])
    }

    // Two days later and an hour later, its 5 PM ping moves to 6 PM that day, as on any promise; one is added, the day
    // before at 9 AM. Break: the 5 PM one left behind, or every date reminding you two days early.
    @Test func pingsGoWithANewDayAndTime() async throws {
        let sent = try await edit(
            pings: [.init(day: "2036-12-29", time: "09:00"), .init(day: "2036-12-30", time: "18:00")],
            day: "2036-12-30", time: "19:00", everyDate: true,
            [Self.rule, Self.board, Self.dateSaved, Self.board, Self.reminderSaved, Self.board, Self.board])
        #expect(
            sent == [
                #"PATCH /v1/regulars/r1 {"remind":{"on":true,"pings":[{"daysBefore":1,"time":"09:00"},{"daysBefore":0,"time":"18:00"}]},"time":"19:00"}"#,
                #"PATCH /v1/bubbles/p1 {"day":"2036-12-30"}"#,
                #"PATCH /v1/reminders/rem1 {"pings":[{"day":"2036-12-29","time":"09:00"},{"day":"2036-12-30","time":"18:00"}]}"#,
            ])
    }

    // A new time by itself: the row shows the ping moved as the server will move it, past midnight too, and there's
    // nothing more to send. Break: the card showing 5 PM for a promise you've moved to 1:30 AM.
    @Test func theCardShowsPingsMoved() async throws {
        let (store, _) = await StopRepeatingTests.store(Self.board, then: [], clock: clock)
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        let (reminder, before) = (try #require(promise.reminder), PromiseCalls.Fields(promise))
        var after = before
        after.time = "01:30"
        let shown = RemindChange().shown(on: reminder, from: before, to: after)
        #expect(shown.pings == [.init(day: "2036-12-29", time: "00:30")])
        #expect(RemindChange(reminder, on: true, toCome: shown.pings, from: before, to: after) == RemindChange())
    }

    // A day another date of the repeat has: this one stays where it was, and so do the pings you picked. Break: they're
    // gone, and nothing says so.
    @Test func aTakenDayKeepsRemindMe() async throws {
        let taken = FakeServer.Answer.json(.conflict, #"{"error":"same_rule_day"}"#)
        let sent = try await edit(
            pings: [.init(day: "2036-12-29", time: "09:00"), .init(day: "2036-12-30", time: "17:00")],
            day: "2036-12-30", everyDate: false, [taken, Self.board, Self.reminderSaved, Self.board, Self.board])
        #expect(sent == [#"PATCH /v1/bubbles/p1 {"day":"2036-12-30"}"#, Self.bothSent])
    }

    // A repeat holds pings from 7 days before to the day itself, so one 10 days before keeps all of them on this date,
    // with no question; with a new time too, the question is about the time, and this date's pings go last, since a new
    // time for every date moves them. Break: the repeat refusing the save, or this date's pings overwritten.
    @Test func aPingARepeatCantHoldStaysOnThisDate() async throws {
        let picked = [Self.tenDaysBefore, Self.atFive]
        let mine =
            #"PATCH /v1/reminders/rem1 {"pings":[{"day":"2036-12-18","time":"09:00"},{"day":"2036-12-28","time":"17:00"}]}"#
        let alone = try await edit(pings: picked, everyDate: nil, [Self.reminderSaved, Self.board, Self.board])
        #expect(alone == [mine])
        let withTime = try await edit(
            pings: picked, time: "19:00", everyDate: true,
            [Self.rule, Self.board, Self.reminderSaved, Self.board, Self.board])
        #expect(withTime == [#"PATCH /v1/regulars/r1 {"time":"19:00"}"#, mine])
    }

    // A time before 3 AM is that night's, as on the server. Break: "every date" reminding you a day late.
    @Test func aPingInTheSmallHoursIsTheDayBefores() {
        let change = RemindChange(pings: [.init(day: Self.day, time: "01:30")])
        #expect(change.forEveryDate(Self.day)?.map(\.daysBefore) == [1])
    }
}

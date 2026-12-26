import NudgeUI
import Testing

@testable import Nudge

/// A reminder that starts to repeat, or repeats another way, as its card sends it (specs/016-repeats, rules 1 and 7).
/// Monday Dec 22 2036.
@MainActor struct MakeRepeatingReminderTests {
    private static let today = "2036-12-22"
    private static let tuesday = "2036-12-23"
    private static let daily = RepeatPick(every: .day, endsOn: "2037-03-01")
    /// The card: due Tuesday, pinging the evening before and that morning.
    private static let card = ReminderDraft(
        what: " Take vitamins ", details: "With food", friendId: "mom", happensOn: tuesday,
        pings: [.init(day: today, time: "18:00"), .init(day: tuesday, time: "09:00")],
        repeats: daily.sent(from: tuesday))
    private static let made = FakeServer.Answer.json(
        .created, #"{"regular":\#(ChangeRepeatingReminderTests.regular),"dates":[]}"#)
    private static let pings =
        #""remind":{"on":true,"pings":[{"daysBefore":1,"time":"18:00"},{"daysBefore":0,"time":"09:00"}]},"#
        + #""repeat":{"endsOn":"2037-03-01","every":"day","startsOn":"2036-12-23"},"text":"Take vitamins"}"#

    // Rule 1: everything on the card goes with the repeat, its pings counted back from the day. Break: a friend or
    // details left off every date, or a ping for the one day it was picked on.
    @Test func aNewOneSendsAllOfTheCard() async throws {
        let (store, server) = await StopRepeatingTests.store(Self.board(), then: [Self.made])
        let repeats = try #require(Self.card.repeats)
        let answer = await RegularCalls.makeReminder(
            store.api, actionId: "a1", Self.card, repeats: repeats, again: false)
        guard case .saved(let reminder) = answer else {
            Issue.record("not saved")
            return
        }
        #expect(
            server.changes == [
                #"POST /v1/regulars {"details":"With food","friendIds":["mom"],"makes":"reminder","# + Self.pings
            ])
        // So the phone asks to send notifications.
        #expect(reminder.pings.count == 2)
    }

    // A saved one becomes the first date of its repeat. Break: the reminder there twice, once on its own and once as
    // the repeat's.
    @Test func aSavedOneBecomesTheFirstDate() async throws {
        let (store, server) = await StopRepeatingTests.store(Self.board(), then: [Self.made])
        let row = try #require(store.board?.reminders.first)
        guard case .saved(let reminder) = await store.sendChange(row, to: Self.card) else {
            Issue.record("not saved")
            return
        }
        #expect(
            server.changes == [
                #"POST /v1/regulars {"details":"With food","friendIds":["mom"],"fromReminderId":"r1","#
                    + #""makes":"reminder","# + Self.pings
            ])
        #expect(reminder.id == "r1")
        #expect(reminder.repeats == "Every day")
    }

    // An earlier try with no answer had made it, with what the card said then: what it says now goes to that repeat.
    // Break: every date with the first try's words, or its old ping.
    @Test func aResendChangesWhatAnEarlierTryMade() async throws {
        let (store, server) = await StopRepeatingTests.store(
            Self.board(), then: [Self.made, ChangeRepeatingReminderTests.rule])
        let repeats = try #require(Self.card.repeats)
        guard
            case .saved = await RegularCalls.makeReminder(
                store.api, actionId: "a1", Self.card, repeats: repeats, again: true)
        else {
            Issue.record("not saved")
            return
        }
        #expect(
            server.changes.last
                == #"PATCH /v1/regulars/g1 {"details":"With food","friendIds":["mom"],"# + Self.pings)
    }

    // Rule 7: another way to repeat goes to every date, with nothing else sent. Break: the pick lost, or the pings of a
    // date that has fewer than its repeat sent as every date's.
    @Test func anotherPickIsEveryDates() async throws {
        let (store, server) = await StopRepeatingTests.store(
            ChangeRepeatingReminderTests.board(), then: [ChangeRepeatingReminderTests.rule])
        let row = try #require(store.board?.reminders.first)
        let fields = ReminderDraft(
            what: row.what, happensOn: row.day, pings: row.pings,
            repeats: RepeatPick(every: .week, weekdays: [1, 3]).sent(from: "2036-12-20"))
        guard case .saved = await store.sendChange(row, to: fields) else {
            Issue.record("not saved")
            return
        }
        #expect(
            server.changes == [
                #"PATCH /v1/regulars/g1 {"repeat":{"every":"week","startsOn":"2036-12-20","weekdays":[1,3]}}"#
            ])
    }

    // Opened again before the card is saved, the tray shows what you picked and still says what it was. Break: the pick
    // forgotten, or "was Every Mon" for a repeat nobody saved.
    @Test func theTrayOpensAgainOnWhatYouPicked() {
        var edit = RepeatEdit(nil, day: Self.today, startsOn: Self.today, times: [])
        edit.choose(RepeatPick(every: .week, weekdays: [1]))
        edit.answered(.init(words: "Every Mon", firstDay: Self.today, line: ""))
        #expect(edit.sent == RepeatPick(every: .week, weekdays: [1]).sent(from: Self.today))
        let again = edit.opened(times: ["09:00"])
        #expect(again.detail == "Every Mon · was Never")
        #expect(again.times == ["09:00"])
        var back = again
        back.choose(nil)
        #expect(back.sent == nil)
    }

    /// Today's tray with "Take vitamins", which doesn't repeat.
    private static func board() -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2036-12-22","name":"Mon","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[{"id":"r1","friendId":null,"what":"Take vitamins","#
                + #""details":"","happensOn":"2036-12-23","day":"2036-12-23","pings":[],"promiseId":null,"on":true,"#
                + #""daysLate":null,"repeat":null,"done":false}]}"#)
    }
}

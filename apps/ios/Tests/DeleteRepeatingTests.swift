import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Deleting a reminder that repeats (specs/016-repeats, rule 8; board "Exploring · repeats and new day", frame 8),
/// against a fake server. Monday Dec 22 2036.
@MainActor struct DeleteRepeatingTests {
    private typealias Words = DeleteQuestion
    private static let today = "2036-12-22"

    private static func reminder(_ what: String = "Take vitamins", day: String = today, done: Bool = false)
        -> ReminderItem
    {
        .init(
            id: "r1", friendId: nil, what: what, details: "", day: day, pings: [], done: done, repeats: "Every day",
            regularId: "g1")
    }

    // Rule 8: each answer says what stays and what goes. Break: "Tomorrow's still comes" for one that comes back in two
    // weeks, or after its last date; "Just today's" on tomorrow's, in the tray today for its ping the evening before; or
    // a ticked one said to go, which the stop leaves under Done.
    @Test func eachAnswerSaysWhatStaysAndWhatGoes() {
        func question(_ reminder: ReminderItem, next: String?, endsOn: String? = nil) -> Words {
            var everyDay = RepeatPick(every: .day)
            everyDay.endsOn = endsOn
            let rule = PromiseCalls.RepeatDates(
                time: nil, pick: everyDay, startsOn: "2036-12-20", days: next.map { [$0] } ?? [])
            return Words(reminder, rule: rule, today: Self.today)
        }
        let every = question(Self.reminder(), next: "2036-12-23")
        #expect(every.title == "Delete “Take vitamins”?")
        #expect(every.message == "It repeats every day.")
        #expect([every.justThis, every.stays] == ["Just today's", "Tomorrow's still comes"])
        #expect(every.goes == "Today's and every later one go")

        #expect(question(Self.reminder(), next: "2036-12-29").stays == "Monday's still comes")
        #expect(question(Self.reminder(), next: "2037-01-05").stays == "The one on Mon, Jan 5 still comes")
        #expect(question(Self.reminder(), next: nil, endsOn: Self.today).stays == "There are none after it")
        #expect(Words(Self.reminder(), rule: nil, today: Self.today).stays == "Only this one goes")

        #expect(question(Self.reminder(done: true), next: "2036-12-23").goes == "Every one not done yet goes")

        let tomorrows = question(Self.reminder(day: "2036-12-23"), next: "2036-12-23")
        #expect([tomorrows.justThis, tomorrows.stays] == ["Just Tue Dec 23", "The others still come"])
        #expect(tomorrows.goes == "Every one from today on goes")
        let last = question(Self.reminder(day: "2036-12-23"), next: "2036-12-23", endsOn: "2036-12-23")
        #expect(last.stays == "There are none after it")
    }

    // The next date is the one Coming up lists, also one of its dates moved by itself. Break: its reminders skipped, so
    // the question only says "Only this one goes".
    @Test func theNextOneIsAsComingUpHasIt() async throws {
        let next = ChangeRepeatingReminderTests.vitamins(day: "2036-12-25", rang: false)
        let comingUp = FakeServer.Answer.json(
            .ok,
            #"{"days":[{"date":"2036-12-25","name":"Thu","items":[{"type":"reminder","reminder":\#(next)}]}],"#
                + #""months":[],"noDayYet":[],"repeating":[\#(ChangeRepeatingReminderTests.regular)]}"#)
        let (store, _) = await store(then: [comingUp])
        await store.readRepeats()
        let question = Words(Self.reminder(), rule: store.repeats["g1"], today: Self.today)
        #expect(question.stays == "Thursday's still comes")
    }

    // Break: a swipe that deletes today's without asking, or a question on a reminder that doesn't repeat.
    @Test func onlyOneThatRepeatsAsksFirst() async throws {
        let (store, server) = await store(then: [])
        let row = try #require(store.board?.reminders.first)
        #expect(store.asksToDelete(row))
        guard case .deleteRepeating(let asked) = store.sheet else {
            Issue.record("no question")
            return
        }
        #expect(asked == row)
        #expect(server.changes.isEmpty)

        store.sheet = nil
        #expect(!store.asksToDelete(.init(id: "r2", friendId: nil, what: "Bins", details: "", day: nil, pings: [])))
        #expect(store.sheet == nil)
    }

    // Break: the stop sent as a delete of today's only, or an Undo that brings back only today's.
    @Test func stopRepeatingEndsTheRepeatAndUndoes() async throws {
        let rule = ChangeRepeatingReminderTests.rule
        let (store, server) = await store(
            then: [rule, StopRepeatingTests.today([]), rule, ChangeRepeatingReminderTests.board()])
        let row = try #require(store.board?.reminders.first)
        await store.stopRepeating(row)
        #expect(server.changes == ["POST /v1/regulars/g1/end {}"])
        #expect(store.board?.reminders.isEmpty == true)
        #expect(store.pill?.kind == .note("Stopped repeating", detail: "Take vitamins"))

        await store.undo(try #require(store.pill?.undo))
        #expect(server.changes.last == "POST /v1/regulars/g1/undo {}")
        #expect(store.board?.reminders.map(\.what) == ["Take vitamins"])
    }

    // A stop that couldn't be saved, then only today's deleted: the newer answer is the one that counts. Break: Try again
    // stops the whole repeat after all.
    @Test func justTodaysDropsAStopThatDidntGetThrough() async throws {
        let (store, server) = await store(then: [])
        let row = try #require(store.board?.reminders.first)
        await store.stopRepeating(row)
        #expect(store.pill?.kind == .couldntSave)
        #expect(store.board?.reminders.count == 1)
        let sent = server.changes.count

        server.answers = [.json(.noContent, ""), StopRepeatingTests.today([])]
        #expect(await store.delete(row))
        await store.tryAgain()
        #expect(server.changes.dropFirst(sent).map { String($0.prefix(24)) } == ["DELETE /v1/reminders/r1 "])
    }

    // The other way round: the Undo of a stop that couldn't be saved outlasts deleting a done one. Break: no Try again
    // left, and the repeat stays stopped.
    @Test func deletingADoneOneKeepsTheStopsUndo() async throws {
        let (store, server) = await store(then: [ChangeRepeatingReminderTests.rule, StopRepeatingTests.today([])])
        let row = try #require(store.board?.reminders.first)
        await store.stopRepeating(row)
        await store.undo(try #require(store.pill?.undo))
        #expect(store.pill?.kind == .couldntSave)

        server.answers = [.json(.noContent, ""), StopRepeatingTests.today([])]
        #expect(await store.delete(row))
        await store.tryAgain()
        #expect(server.changes.last == "POST /v1/regulars/g1/undo {}")
    }

    private func store(then answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        await StopRepeatingTests.store(ChangeRepeatingReminderTests.board(), then: answers)
    }
}

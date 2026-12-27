import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The morning check-in: answers picked with a tap and sent by Open Today (specs/008-stars-streak, "The morning
/// check-in"), with the server stood in for at `CheckInSource`. Today is Thu, Dec 31 unless said.
@MainActor struct CheckInTests {
    private let defaults = UserDefaults(suiteName: "check-in-\(UUID().uuidString)")!
    private let clock = ManualClock()

    private func store(_ server: CheckInServer, today: String = "2026-12-31") -> CheckInStore {
        CheckInStore(source: server, account: "tim", defaults: defaults, clock: clock, today: { today })
    }

    private func opened(_ rows: [CheckInRow] = [.mom, .leo], today: String = "2026-12-31") async -> (
        CheckInStore, CheckInServer
    ) {
        let server = CheckInServer(rows)
        let store = store(server, today: today)
        await store.read()
        return (store, server)
    }

    private func question(_ store: CheckInStore, _ row: CheckInRow) throws -> CheckInQuestion {
        try #require(store.questions.first { $0.rows.contains { $0.id == row.id } })
    }

    // "Opens before Today when something from an earlier day has no answer." Break: it not opening by itself, or
    // opening again on every read.
    @Test func opensByItselfOnceAnOpen() async {
        let (store, _) = await opened()
        #expect(store.shown)
        store.shown = false
        await store.read()
        #expect(!store.shown)
        // Back to the app later, still unanswered.
        store.opensOnNextRead = true
        await store.read()
        #expect(store.shown)
    }

    // Break: an empty sheet in the way of Today every morning.
    @Test func nothingToAskDoesntOpenIt() async {
        #expect(await !opened([]).0.shown)
        let offline = store(CheckInServer(nil))
        await offline.read()
        #expect(!offline.shown)
    }

    // "Open Today is faded until every row has an answer." Break: a Yes to Leo's day sent without what you did, which
    // the server refuses; or anything sent before Open Today.
    @Test func openTodayWaitsForEveryAnswer() async throws {
        let (store, server) = await opened()
        #expect(!store.isAnswered)
        store.pick(.yes, for: try question(store, CheckInRow.mom))
        store.pick(.yes, for: try question(store, CheckInRow.leo))
        #expect(!store.isAnswered)
        await store.openToday()
        #expect(server.sent.isEmpty)

        store.pick(.call, for: try question(store, CheckInRow.leo))
        #expect(store.isAnswered)
        await store.openToday()
        #expect(!store.shown)
        // The due day first: a kept promise also answers that friend's due day.
        #expect(server.sent.map(\.friendId) == ["leo", "mom"])
        #expect(server.sent.map(\.given) == [.init(answer: .yes, countsAs: "call"), .init(answer: .yes)])
    }

    // "I didn't do the rest" with some answered. Break: it writing over what you said you did; or Didn't sent as
    // letting go, which puts the flame out.
    @Test func didntDoTheRestKeepsWhatYouPicked() async throws {
        let (store, server) = await opened()
        store.pick(.text, for: try question(store, CheckInRow.leo))
        store.didNotDoTheRest()
        await store.openToday()
        #expect(server.sent.map(\.given) == [.init(answer: .yes, countsAs: "text"), .init(answer: .notYet)])
    }

    // Change, and Clear my answers. Break: a cleared answer still sent.
    @Test func changeAndClearTakeAnswersBack() async throws {
        let (store, server) = await opened()
        store.didNotDoTheRest()
        store.clear(try question(store, CheckInRow.mom))
        #expect(!store.isAnswered)
        #expect(store.picks.count == 1)
        store.clearAll()
        #expect(store.picks.isEmpty)
        await store.openToday()
        #expect(server.sent.isEmpty)
    }

    // "A repeating promise lists its missed dates." Break: Thursday's missed call sent as done because Wednesday's was
    // ticked; or a question for each date.
    @Test func missedDatesShareOneQuestion() async throws {
        let calls = ["2026-12-30", "2026-12-31"].map { day in
            CheckInRow(
                day: day, bubbleId: day, friendId: "mom", name: "Mom", kind: .promise, title: "Call Mom",
                regularId: "calls")
        }
        let (store, server) = await opened(calls, today: "2027-01-01")
        #expect(store.questions.count == 1)
        let question = try question(store, calls[0])
        store.tick("2026-12-31", for: question)
        store.tick("2026-12-31", for: question)
        #expect(!store.isAnswered)
        store.tick("2026-12-30", for: question)
        await store.openToday()
        #expect(server.sent.map(\.day) == ["2026-12-30", "2026-12-31"])
        #expect(server.sent.map(\.given) == [.init(answer: .yes), .init(answer: .notYet)])
    }

    // "After days away … Did it asks which day." Leo was due Wed; you called on Fri. Break: Friday's call counted on
    // Wednesday, so the two late days go away.
    @Test func daysLaterItSaysWhichDay() async throws {
        let (store, server) = await opened([CheckInRow.leo], today: "2027-01-03")
        let due = try question(store, CheckInRow.leo)
        #expect(due.daysToPick(today: "2027-01-03") == ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"])
        store.pick(.call, for: due)
        #expect(!store.isAnswered)
        store.pick(day: "2027-01-01", for: due)
        await store.openToday()
        #expect(server.sent.map(\.given) == [.init(answer: .yes, countsAs: "call", doneOn: "2027-01-01")])
    }

    // Break: a tap while it sends changing the answer on screen but not the one sent, or a second tap sending twice.
    @Test func tapsDoNothingWhileItSends() async throws {
        let (store, server) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        server.holdNext = true
        let opening = Task { await store.openToday() }
        while server.held == nil { await Task.yield() }
        store.pick(.letGo, for: try question(store, CheckInRow.mom))
        store.clearAll()
        await store.openToday()
        #expect(store.picks.values.map(\.answer) == [.notYet])
        server.letGo()
        await opening.value
        #expect(server.sent.count == 1)
    }

    // "No connection: Today still opens, answers stay on the phone and send later." Break: stuck on the sheet, the
    // answers lost when the app closes, asked again meanwhile, or sent the second time as if they were new.
    @Test func withNoConnectionTheAnswersGoOutLater() async throws {
        let (store, server) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        server.answersCome = .failed
        await store.openToday()
        #expect(!store.shown)

        let nextLaunch = self.store(server)
        await nextLaunch.read()
        #expect(!nextLaunch.shown)
        server.answersCome = nil
        await nextLaunch.read()
        #expect(Set(server.sent.map(\.actionId)).count == 1)
        let tries = server.sent.count
        await nextLaunch.read()
        #expect(server.sent.count == tries)
    }

    // A connection that hangs. Break: Today kept behind the sheet for as long as the network takes.
    @Test func todayOpensWithinFourSeconds() async throws {
        let (store, server) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        server.holdNext = true
        let opening = Task { await store.openToday() }
        await clock.waitForSleepers(1)
        while server.held == nil { await Task.yield() }
        #expect(store.shown)
        clock.advance(by: .seconds(4))
        while store.shown { await Task.yield() }
        #expect(server.held != nil)
        server.letGo()
        await opening.value
    }

    // Answered on another phone meanwhile, or its 6 days have passed. Break: it holding back every answer after it.
    @Test func aRefusedAnswerIsDropped() async throws {
        let (store, server) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        server.answersCome = .refused
        await store.openToday()
        #expect(!store.shown)
        server.answersCome = nil
        store.opensOnNextRead = true
        await store.read()
        #expect(server.sent.count == 1)
        // The server still has it open, so it's asked again.
        #expect(store.shown)
        #expect(store.picks.isEmpty)
    }

    // Break: the sheet left asking about what you answered on another phone.
    @Test func answeredElsewhereItCloses() async {
        let (store, server) = await opened()
        server.rows = []
        await store.read()
        #expect(!store.shown)
    }

    // Break: one person's answers sent for whoever signs in next on this phone.
    @Test func signingOutForgetsWhatIsUnsent() async {
        let (store, server) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        server.answersCome = .failed
        await store.openToday()
        store.forget()
        await self.store(server).read()
        #expect(server.sent.count == 1)
    }

    // Break: the stars you earned not in the count on Today until the next refresh.
    @Test func theStarsCountMoves() async {
        let (store, _) = await opened([CheckInRow.mom])
        store.didNotDoTheRest()
        await confirmation { moved in
            let listening = NotificationCenter.default.addObserver(
                forName: StarsNow.moved, object: nil, queue: nil
            ) { note in
                if note.object as? StarsNow == StarsNow(total: 400, week: 270) { moved() }
            }
            await store.openToday()
            NotificationCenter.default.removeObserver(listening)
        }
    }
}

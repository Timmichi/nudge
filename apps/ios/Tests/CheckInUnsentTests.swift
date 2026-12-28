import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The check-in's answers kept on the phone until they get through (specs/008-stars-streak, "The morning check-in",
/// "No connection"). Today is Thu, Dec 31.
@MainActor struct CheckInUnsentTests {
    private let defaults = UserDefaults(suiteName: "check-in-\(UUID().uuidString)")!

    private func store(_ server: CheckInServer) -> CheckInStore {
        CheckInStore(source: server, account: "tim", defaults: defaults, clock: ManualClock(), today: { "2026-12-31" })
    }

    /// Didn't for everything, then Open Today, with every answer coming to `result`.
    private func answered(_ rows: [CheckInRow], _ result: CheckInSent) async -> (CheckInStore, CheckInServer) {
        let server = CheckInServer(rows)
        let store = store(server)
        await store.read()
        store.didNotDoTheRest()
        server.answersCome = result
        await store.openToday()
        return (store, server)
    }

    // "No connection: Today still opens, answers stay on the phone and send later." Break: stuck on the sheet, the
    // answers lost when the app closes, asked again meanwhile, or sent the second time as if they were new.
    @Test func withNoConnectionTheAnswersGoOutLater() async throws {
        let (store, server) = await answered([CheckInRow.mom], .failed)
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

    // Answered on another phone meanwhile, or its 6 days have passed. Break: it holding back every answer after it.
    @Test func aRefusedAnswerIsDropped() async throws {
        let (store, server) = await answered([CheckInRow.mom], .refused)
        #expect(!store.shown)
        server.answersCome = nil
        store.opensOnNextRead = true
        await store.read()
        #expect(server.sent.count == 1)
        // The server still has it open, so it's asked again.
        #expect(store.shown)
        #expect(store.picks.isEmpty)
    }

    // Break: one person's answers sent for whoever signs in next on this phone.
    @Test func signingOutForgetsWhatIsUnsent() async {
        let (store, server) = await answered([CheckInRow.mom], .failed)
        store.forget()
        await self.store(server).read()
        #expect(server.sent.count == 1)
    }

    // "Didn't" kept on this phone, then "Did it" on another. Break: the kept one sent anyway, which the server takes as
    // a change of mind.
    @Test func anAnswerFromAnotherPhoneStands() async {
        let (store, server) = await answered([CheckInRow.mom], .failed)
        server.answersCome = nil
        server.rows = []
        await store.read()
        #expect(server.sent.count == 1)
    }

    // Break: one answer the server breaks on holding back Mom's every time, until that day is too old to answer.
    @Test func oneTheServerBreaksOnHoldsUpNoOther() async {
        let server = CheckInServer([CheckInRow.mom, CheckInRow.leo])
        server.breaksOn = ["leo"]
        let store = store(server)
        await store.read()
        store.didNotDoTheRest()
        await store.openToday()
        #expect(server.sent.map(\.friendId) == ["leo", "mom"])
        // Leo's is tried again, once for each read.
        await store.read()
        #expect(server.sent.map(\.friendId) == ["leo", "mom", "leo"])
    }

    // Break: Today still showing Mom as late, because it loaded while your answer was going out.
    @Test func todayHearsWhenAKeptAnswerGoesOut() async {
        let (store, server) = await answered([CheckInRow.mom], .failed)
        var heard = 0
        store.sentLater = { heard += 1 }
        await store.read()
        #expect(heard == 0)
        server.answersCome = nil
        await store.read()
        #expect(heard == 1)
        await store.read()
        #expect(heard == 1)
    }

    // Break: "Your flame is going out" about Mom, from the board read while your answer about her was still going out.
    @Test func theFlamesScreensWaitForAKeptAnswer() async {
        let (store, server) = await answered([CheckInRow.mom], .failed)
        #expect(!store.goesFirst)
        server.answersCome = nil
        server.holdNext = true
        let reading = Task { await store.read() }
        while server.held == nil { await Task.yield() }
        #expect(store.goesFirst)
        server.letGo()
        await reading.value
        #expect(!store.goesFirst)
    }

    // Open since last night, so Today's page still says Dec 30. Break: "yesterday" meaning Tuesday, and what you did
    // counted for the wrong day. Staging's "Next day" runs ahead of the clock.
    @Test func aPageFromLastNightIsNotToday() throws {
        let morning = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 9)))
        #expect(CheckInStore.today(shown: "2026-12-30", now: morning) == "2026-12-31")
        #expect(CheckInStore.today(shown: "2027-01-02", now: morning) == "2027-01-02")
        #expect(CheckInStore.today(shown: nil, now: morning) == "2026-12-31")
    }
}

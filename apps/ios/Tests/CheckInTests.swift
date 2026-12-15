import Foundation
import Testing

@testable import Nudge

/// The check-in's answers before Submit (main spec F7, "Settling a day"; F4, "What happens to the promised thing"),
/// with the server stood in for at `CheckInSource`, and its answers to POST /v1/check-in read from the network.
@MainActor struct CheckInTests {
    /// Stands in for the server: the days it has waiting, and what Submit comes to.
    @MainActor final class Server: CheckInSource {
        var days: [CheckInDay]
        var answer: CheckInSubmitted
        private(set) var sent: [[CheckInStore.Sent]] = []

        init(_ days: [CheckInDay], answer: CheckInSubmitted = .settled) {
            self.days = days
            self.answer = answer
        }

        func waiting() async -> [CheckInDay]? { days }

        func submit(actionId: String, answers: [CheckInStore.Sent]) async -> CheckInSubmitted {
            sent.append(answers)
            return answer
        }
    }

    private func api(_ transport: StubTransport) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport, accessToken: { realToken })
    }

    private static let closes = Date(timeIntervalSince1970: 1_800_000_000)
    private static let callPriya = CheckInRow(
        day: "2026-12-14", bubbleId: "b1", friendId: "priya", title: "Call Priya", kind: .promise,
        answers: [.yes, .no], needsAnswer: true)
    private static let textNoah = CheckInRow(
        day: "2026-12-14", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
        answers: [.yes, .moveToToday],
        needsAnswer: true)
    private static let run = CheckInRow(
        day: "2026-12-14", bubbleId: "b3", friendId: nil, title: "Go for a run", kind: .promise, answers: [.yes, .no],
        needsAnswer: false)
    private static let monday = CheckInDay(day: "2026-12-14", closesAt: closes, rows: [callPriya, textNoah, run])

    private func store(_ server: Server) async -> CheckInStore {
        let store = CheckInStore(source: server)
        await store.read()
        return store
    }

    // Break: the sheet not opening by itself on the first open, or opening again on every read (after each answer).
    @Test func opensByItselfOnceAnOpen() async {
        let store = await store(Server([Self.monday]))
        #expect(store.shown)
        store.shown = false
        await store.read()
        #expect(!store.shown)
        store.opensOnNextRead = true
        await store.read()
        #expect(store.shown)
    }

    // Break: Submit going with a row unanswered, or waiting on a promise to yourself, which may be left blank.
    @Test func submitWaitsForEveryRowButAPromiseToYourself() async {
        let store = await store(Server([Self.monday]))
        #expect(store.left == 2)
        #expect(!store.canSubmit)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.moveToToday, for: Self.textNoah)
        #expect(store.left == 0)
        #expect(store.canSubmit)
    }

    // Break: a No on a promise not asking "Still want to…?", or asking with nothing picked, so Submit stays off.
    @Test func aNoOnAPromiseAsksWithSkipPicked() async {
        let store = await store(Server([Self.monday]))
        store.pick(.no, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        #expect(store.stillWant[Self.callPriya.id] == .skip)
        #expect(store.canSubmit)
        // Pick a new day waits for its day.
        store.stillWant[Self.callPriya.id] = .pickNewDay(nil)
        #expect(!store.canSubmit)
        store.stillWant[Self.callPriya.id] = .pickNewDay("2026-12-17")
        #expect(store.canSubmit)
        // Changing the No to a Yes drops the question.
        store.pick(.yes, for: Self.callPriya)
        #expect(store.stillWant[Self.callPriya.id] == nil)
    }

    // Break: one rhythm nudge waiting on two days answered as one row (from /code-review).
    @Test func theSameBubbleOnTwoDaysIsTwoRows() async {
        let tuesday = CheckInRow(
            day: "2026-12-15", bubbleId: "b2", friendId: "noah", title: "Text Noah", kind: .rhythm,
            answers: [.yes, .moveToToday], needsAnswer: true)
        let store = await store(
            Server([Self.monday, CheckInDay(day: "2026-12-15", closesAt: Self.closes, rows: [tuesday])]))
        store.pick(.yes, for: Self.textNoah)
        #expect(store.answers[tuesday.id] == nil)
        #expect(store.left == 2)
    }

    // Break: Submit sending the question under a No that was changed to Yes, or losing your answers when it fails.
    @Test func submitSendsTheAnswersAndKeepsThemWhenItFails() async {
        let server = Server([Self.monday], answer: .failed)
        let store = await store(server)
        store.pick(.no, for: Self.callPriya)
        store.stillWant[Self.callPriya.id] = .friendCancelled
        store.pick(.yes, for: Self.textNoah)
        #expect(await store.submit() == nil)
        #expect(store.failed)
        #expect(store.answers.count == 2)

        server.answer = .settled
        let sent = await store.submit()
        #expect(
            sent == [
                .init(day: "2026-12-14", bubbleId: "b1", friendId: "priya", answer: .no, stillWant: .friendCancelled),
                .init(day: "2026-12-14", bubbleId: "b2", friendId: "noah", answer: .yes, stillWant: nil),
            ])
        #expect(store.days.isEmpty)
        #expect(pill(store, Self.closes) == nil)
    }

    // Break: a Submit whose answers no longer wait (a resend after a lost answer, or the check-in closed by itself)
    // shown as failed, with the old answers kept (specs/008-stars-streak, "The API": 409 not_waiting).
    @Test func submitNoLongerWaitingReloadsInsteadOfFailing() async {
        let conflict = StubTransport(status: .conflict, json: #"{"error":"not_waiting"}"#)
        #expect(await CheckInCalls(api: api(conflict)).submit(actionId: UUID().uuidString, answers: []) == .reload)

        let server = Server([Self.monday], answer: .reload)
        let store = await store(server)
        store.pick(.yes, for: Self.callPriya)
        store.pick(.yes, for: Self.textNoah)
        server.days = []
        #expect(await store.submit() == nil)
        #expect(!store.failed)
        #expect(store.answers.isEmpty)
        #expect(store.days.isEmpty)
        #expect(!store.shown)
    }

    // Break: reading a day with no result (it had settled before, and this Submit only gave it stars) as a failed
    // Submit (specs/008-stars-streak, "The API": a day's result is null then).
    @Test func aDayWithNoResultStillSettles() async throws {
        let ok = StubTransport(
            json: #"""
                {"days":[{"day":"2026-12-13","result":null,"pips":[],"stars":{"kind":1,"keptYourWord":0}}],
                 "streak":{"days":4,"best":9,"atRisk":false}}
                """#)
        let calls = CheckInCalls(api: api(ok))
        let sent = CheckInStore.Sent(
            day: "2026-12-13", bubbleId: "b1", friendId: "priya", answer: .no, stillWant: .didItAnotherDay("2026-12-14")
        )
        #expect(await calls.submit(actionId: UUID().uuidString, answers: [sent]) == .settled)
        // Did it another day goes with its day.
        let body = try #require(ok.bodies.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) })
        let answer = try #require(((body as? [String: Any])?["answers"] as? [[String: Any]])?.first)
        #expect(answer["after"] as? String == "another_day")
        #expect(answer["doneOn"] as? String == "2026-12-14")
    }

    // Break: the pill not naming the day that counts as missed, not counting down in the last hour, or still counting
    // once the time has passed (main spec F7, the pill's wording 2026-12-15: "2 to settle · Monday counts as missed at
    // 8:40 PM", "… in 42 min").
    @Test func thePillNamesTheDayAndCountsDownInTheLastHour() async {
        let store = await store(Server([Self.monday]))
        let at = CheckInStore.time(Self.closes)
        #expect(
            pill(store, Self.closes.addingTimeInterval(-3 * 3600))
                == "3 to settle · Monday counts as missed at \(at)")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-42 * 60))
                == "3 to settle · Monday counts as missed in 42 min")
        #expect(pill(store, Self.closes.addingTimeInterval(60)) == "3 to settle · Monday counts as missed now")
    }

    // Break: the pill not saying the streak is at stake when the server says that day would end it (main spec F7:
    // "Settle by 8:40 PM to keep your 12-day streak").
    @Test func thePillSaysWhenTheStreakIsAtStake() async {
        var monday = Self.monday
        monday.streakAtRisk = true
        monday.streak = 12
        let store = await store(Server([monday]))
        let at = CheckInStore.time(Self.closes)
        #expect(
            pill(store, Self.closes.addingTimeInterval(-3 * 3600))
                == "Settle by \(at) to keep your 12-day streak")
        #expect(
            pill(store, Self.closes.addingTimeInterval(-42 * 60))
                == "Settle in 42 min to keep your 12-day streak")
    }

    /// The pill's words with its no-break spaces and hyphen as plain ones, to compare with the spec's.
    private func pill(_ store: CheckInStore, _ now: Date) -> String? {
        store.pillWords(now: now)?.replacing("\u{A0}", with: " ").replacing("\u{2011}", with: "-")
    }
}

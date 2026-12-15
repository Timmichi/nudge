import Foundation
import Testing

@testable import Nudge

/// The server's answers to POST /v1/check-in (specs/008-stars-streak, "The API"), read from the network.
@MainActor struct CheckInCallsTests {
    private func calls(_ transport: StubTransport) -> CheckInCalls {
        CheckInCalls(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }))
    }

    // Break: a 409 not_waiting (a resend after a lost answer, or the check-in closed by itself) read as a failed
    // Submit, so the sheet says it couldn't send and keeps answers that can never go in.
    @Test func noLongerWaitingMeansReadItAgain() async {
        let conflict = StubTransport(status: .conflict, json: #"{"error":"not_waiting"}"#)
        #expect(await calls(conflict).submit(actionId: UUID().uuidString, answers: []) == .reload)
    }

    // Break: reading a day with no result (it had settled before, and this Submit only gave it stars) as a failed
    // Submit (a day's result is null then), or Did it another day sent without its day.
    @Test func aDayWithNoResultStillSettles() async throws {
        let ok = StubTransport(
            json: #"""
                {"days":[{"day":"2026-12-13","result":null,"pips":[],"stars":{"kind":1,"keptYourWord":0}}],
                 "streak":{"days":4,"best":9,"atRisk":false}}
                """#)
        let sent = CheckInStore.Sent(
            day: "2026-12-13", bubbleId: "b1", friendId: "priya", answer: .no, stillWant: .didItAnotherDay("2026-12-14")
        )
        #expect(await calls(ok).submit(actionId: UUID().uuidString, answers: [sent]) == .settled)
        let body = try #require(ok.bodies.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) })
        let answer = try #require(((body as? [String: Any])?["answers"] as? [[String: Any]])?.first)
        #expect(answer["after"] as? String == "another_day")
        #expect(answer["doneOn"] as? String == "2026-12-14")
    }
}

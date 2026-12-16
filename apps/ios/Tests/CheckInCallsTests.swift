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

    // Tim, 2026-12-16: a new day is per friend. Break: one call per promise (Noah's Tuesday lost, or made on
    // Monday with Priya), a friend on Skip made up anyway, or a promise to yourself sent with an empty list.
    @Test func newDaysGoPerPromiseAndDay() {
        func sent(_ bubble: String, _ friend: String?, _ still: StillWant) -> CheckInStore.Sent {
            CheckInStore.Sent(day: "2026-12-13", bubbleId: bubble, friendId: friend, answer: .no, stillWant: still)
        }
        let asks = NewDayAsk.from([
            sent("basketball", "priya", .pickNewDay("2026-12-14")),
            sent("basketball", "noah", .pickNewDay("2026-12-15")),
            sent("basketball", "sam", .pickNewDay("2026-12-14")),
            sent("basketball", "lee", .skip),
            sent("run", nil, .pickNewDay("2026-12-16")),
        ])
        #expect(
            asks == [
                NewDayAsk(bubbleId: "basketball", day: "2026-12-14", friendIds: ["priya", "sam"]),
                NewDayAsk(bubbleId: "basketball", day: "2026-12-15", friendIds: ["noah"]),
                NewDayAsk(bubbleId: "run", day: "2026-12-16", friendIds: nil),
            ])
    }

    // Break: the friends left out of the call, so the server makes up every missed part again; or sent as [] on a
    // promise to yourself, which the server refuses.
    @Test func aNewDaySendsOnlyItsFriends() async throws {
        func body(_ friendIds: [String]?) async throws -> [String: Any] {
            let stub = StubTransport(status: .conflict, json: #"{"error":"nothing_to_make_up"}"#)
            let api = APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: stub, accessToken: { realToken })
            _ = await PromiseCalls.newDay(
                api, id: "b1", newId: UUID().uuidString, day: "2026-12-14", friendIds: friendIds)
            let sent = try #require(
                stub.bodies.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) })
            return try #require(sent as? [String: Any])
        }
        #expect(try await body(["priya"])["friendIds"] as? [String] == ["priya"])
        #expect(try await body(nil)["friendIds"] == nil)
    }
}

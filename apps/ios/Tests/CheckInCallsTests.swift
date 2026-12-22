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

    private static let callPriya = CheckInRow(
        day: "2026-12-13", bubbleId: "b1", friendId: "priya", title: "Call Priya", kind: .promise,
        answers: [.yes, .no],
        needsAnswer: true)

    // Break: a 409 not_waiting on a tap (its day settled or closed meanwhile) read as a tap that couldn't save, so the
    // row offers Try again for an answer that can never go in.
    @Test func aTapNoLongerWaitingMeansReadItAgain() async {
        let conflict = StubTransport(status: .conflict, json: #"{"error":"not_waiting"}"#)
        let tap = CheckInTap(actionId: UUID().uuidString, row: Self.callPriya, answer: .yes, then: nil)
        #expect(await calls(conflict).answer(tap) == .notWaiting)
    }

    // A 400 (a day picked under a No that is out of range by now, after 3 AM): sending it again can't help. Break: the
    // row offering Try again, which gets the same 400 every time (/code-review).
    @Test func aRefusedTapMeansReadItAgain() async {
        let refused = StubTransport(status: .badRequest, json: #"{"error":"bad_request"}"#)
        let tap = CheckInTap(actionId: UUID().uuidString, row: Self.callPriya, answer: .yes, then: nil)
        #expect(await calls(refused).answer(tap) == .notWaiting)
    }

    // specs/008-stars-streak, "The API": POST /check-in/answers. Break: Did it another day sent without its day, the
    // stars line missing Kept your word, or the stars chip given the wrong total.
    @Test func aPickUnderANoGoesWithItsDayAndComesBackSaved() async throws {
        let ok = StubTransport(
            json: #"""
                {"changeId":"c1","row":{"bubbleId":"b1","friendId":"priya","day":"2026-12-13","answer":"no",
                 "after":"another_day","doneOn":"2026-12-12","newDay":null},
                 "stars":{"kind":30,"keptYourWord":10,"noneBecause":null,"weekFull":false},
                 "starsNow":{"total":125,"week":85},"closed":[],"dayAnswered":true,
                 "standing":"showed_up"}
                """#)
        let tap = CheckInTap(
            actionId: UUID().uuidString, row: Self.callPriya, answer: .no, then: .didItAnotherDay("2026-12-12"))
        #expect(
            await calls(ok).answer(tap)
                == .saved(
                    CheckInGiven(answer: .no, then: .didItAnotherDay("2026-12-12"), stars: 40),
                    stars: StarsNow(total: 125, week: 85), closed: [], standing: .showedUp))
        let body = try #require(ok.bodies.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) })
        let sent = try #require(body as? [String: Any])
        #expect(sent["after"] as? String == "another_day")
        #expect(sent["doneOn"] as? String == "2026-12-12")
        #expect(sent["day"] as? String == "2026-12-13")
    }

    // "Settle opens the sheet with the answers already given" (GET /check-in's answered). Break: an answered row read
    // as waiting, or dropped.
    @Test func answeredRowsComeWithTheirAnswer() async {
        let ok = StubTransport(
            json: #"""
                {"days":[{"day":"2026-12-13","closesAt":"2026-12-14T04:40:00.000Z","streakAtRisk":false,"streak":3,
                 "standing":"showed_up","rows":[],"answered":[{"bubbleId":"b1","friendId":"priya","shortName":"Priya","title":"Call Priya",
                 "kind":"promise","day":"2026-12-13","required":true,"answers":["yes","no"],"answer":"yes","after":null,
                 "doneOn":null,"newDay":null,"changeId":"c1",
                 "stars":{"kind":80,"keptYourWord":0,"noneBecause":null,"weekFull":false}}]}]}
                """#)
        let days = await calls(ok).waiting()
        #expect(days?.first?.rows.map(\.given) == [CheckInGiven(answer: .yes, then: nil, stars: 80)])
        // What the day comes to, for the sheet's header. Break: the server's standing dropped, so it reads open.
        #expect(days?.first?.standing == .showedUp)
    }

    // The question under a No is the server's (docs/copy.md, "Names in sentences"). Break: "Still want to hotpot?",
    // made from the title on the phone.
    @Test func aRowComesWithItsStillWantQuestion() async {
        let ok = StubTransport(
            json: #"""
                {"days":[{"day":"2026-12-13","closesAt":"2026-12-14T04:40:00.000Z","streakAtRisk":false,"streak":3,
                 "standing":"open","answered":[],"rows":[{"bubbleId":"b1","friendId":"rachel","shortName":"Rachel",
                 "title":"Hotpot","sentence":"Hotpot with Rachel","shortSentence":"Hotpot with Rachel",
                 "stillWant":"Still want hotpot with Rachel?","kind":"promise","day":"2026-12-13","required":true,
                 "answers":["yes","no"]}]}]}
                """#)
        let rows = await calls(ok).waiting()?.first?.rows
        #expect(rows?.map(StillWantPicks.question) == ["Still want hotpot with Rachel?"])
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

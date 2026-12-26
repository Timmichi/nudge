import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// GET /v1/check-in and POST /v1/check-in/answers (specs/008-stars-streak, "The API"), read from the network.
@MainActor struct CheckInCallsTests {
    private func calls(_ transport: StubTransport) -> CheckInCalls {
        CheckInCalls(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }))
    }

    private static func send(_ answer: CheckInAnswer, _ countsAs: CountsAs? = nil, to row: CheckInRow) -> CheckInSend {
        CheckInSend(
            actionId: UUID().uuidString, row: row, given: CheckInGiven(answer: answer, countsAs: countsAs))
    }

    // A 409 (answered on another phone meanwhile) or a 400 (its 6 days have passed): sending it again can't help.
    // Break: the card offering Try again for an answer that can never go in.
    @Test(arguments: [(409, "not_waiting"), (400, "bad_request")])
    func aRefusedAnswerMeansReadItAgain(_ status: Int, _ error: String) async {
        let refused = StubTransport(status: .init(code: status), json: #"{"error":"\#(error)"}"#)
        #expect(await calls(refused).answer(Self.send(.yes, to: CheckInTests.mom)) == .notWaiting)
    }

    // specs/008-stars-streak, "The API": POST /check-in/answers. Break: what you did left out, so the server refuses a
    // Yes on a due day; the wrong day answered; or the due day it covered not taken off the sheet.
    @Test func aYesOnADueDayGoesWithWhatYouDid() async throws {
        let ok = StubTransport(
            json: #"""
                {"changeId":"c1","row":{"bubbleId":"due","friendId":"leo","day":"2026-12-30","answer":"yes",
                 "after":null,"doneOn":null,"newDay":null},
                 "stars":{"kind":20,"keptYourWord":0,"noneBecause":null,"weekFull":false},
                 "starsNow":{"total":360,"week":260},
                 "closed":[{"bubbleId":"OLD","friendId":"leo","day":"2026-12-29"}],"dayAnswered":true,
                 "standing":"open"}
                """#)
        #expect(
            await calls(ok).answer(Self.send(.yes, .call, to: CheckInTests.leo))
                == .saved(stars: StarsNow(total: 360, week: 260), closed: ["2026-12-29/old/leo"]))
        let body = try #require(ok.bodies.first.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) })
        let sent = try #require(body as? [String: String])
        #expect(sent["answer"] == "yes")
        #expect(sent["countsAs"] == "call")
        #expect(sent["day"] == "2026-12-30")
        #expect(sent["friendId"] == "leo")
    }

    // Break: an answer given earlier today shown as waiting, or a title that isn't a verb asked as "Did you hotpot?".
    @Test func theQuestionsComeWithTheirAnswersAndWords() async throws {
        let old =
            #"{"bubbleId":"hotpot","friendId":"ingrid","shortName":"Ingrid","title":"Hotpot","#
            + #""sentence":"Hotpot with Ingrid","shortSentence":"Hotpot with Ingrid","#
            + #""stillWant":"Still want hotpot with Ingrid?","kind":"promise","day":"2026-12-30","required":true,"#
            + #""answers":["yes","no"]}"#
        let questions =
            #"[{"bubbleId":"hotpot","friendId":"ingrid","shortName":"Ingrid","kind":"promise","day":"2026-12-30","#
            + #""title":"Hotpot","sentence":"Hotpot with Ingrid","shortSentence":"Hotpot with Ingrid","#
            + #""countsAs":"meet_up","answers":["yes","not_yet","cancelled","let_go"],"answer":null,"doneOn":null,"#
            + #""changeId":null},"#
            + #"{"bubbleId":"due","friendId":"leo","shortName":"Leo","kind":"due_day","day":"2026-12-30","#
            + #""title":"Text Leo","sentence":"Text Leo","shortSentence":"Text Leo","countsAs":"call","#
            + #""answers":["yes","not_yet"],"answer":"yes","doneOn":"2026-12-30","changeId":"c1"}]"#
        let ok = StubTransport(
            json: #"{"days":[{"day":"2026-12-30","closesAt":"2026-12-31T04:40:00.000Z","streakAtRisk":false,"#
                + #""streak":3,"standing":"open","answered":[],"rows":[\#(old)]}],"questions":\#(questions)}"#)
        let rows = try #require(await calls(ok).waiting())
        #expect(rows.map(\.promised).first == .happened("hotpot with Ingrid"))
        #expect(rows.map(\.given) == [nil, CheckInGiven(answer: .yes, countsAs: .call)])
        #expect(CheckInCalls.promised("Still want to call Mom?") == .did("call Mom"))
    }

    // Today's staging server doesn't send the questions yet. Break: the check-in failing to read, so it never settles.
    @Test func aServerWithoutQuestionsHasNothingToAsk() async {
        #expect(await calls(StubTransport(json: #"{"days":[]}"#)).waiting() == [])
    }

    // Break: the friends left out of the call, so the server makes up every missed part again; or sent as
    // [] when none are named, which the server refuses.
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

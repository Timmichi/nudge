import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Tapping what you did on "Catch up with Leo" (specs/008-stars-streak, "Bubbles" and "Stars"; board b1).
@MainActor struct CatchUpTests {
    private static func today(open: Bool) -> FakeServer.Answer {
        let leo =
            #"{"id":"due","kind":"nudge","nudgeType":"rhythm","text":"Ask about the new job","details":"","#
            + #""countsAs":"text","stars":10,"day":"2026-12-30","time":null,"state":"open","label":"Rhythm · due today","#
            + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
            + #""friends":[{"id":"leo","shortName":"Leo 🎸","state":"open","doneOn":null}],"writtenBy":"nudge"}"#
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-30","name":"Wed","#
                + #""bubbles":[\#(open ? leo : "")],"friends":[],"done":\#(open ? 0 : 1),"total":1}],"#
                + #""stars":{"total":340,"week":240,"weekLimit":400},"toSettle":null}"#)
    }

    private static let called = FakeServer.Answer.json(
        .created,
        #"{"bubble":{"id":"made","kind":"caught_up","nudgeType":null,"text":"Caught up with Leo","details":"","#
            + #""countsAs":"call","stars":20,"day":"2026-12-30","time":null,"state":"done","label":"Caught up","#
            + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[]},"stars":{"kind":20,"keptYourWord":0,"noneBecause":null},"#
            + #""starTotal":360,"changeId":"change-1","#
            + #""rhythmRenewed":[{"friendId":"leo","shortName":"Leo 🎸","nextDueOn":"2027-01-13"}],"stillWant":null}"#)

    private func store(_ transport: FakeServer) async -> TodayStore {
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }),
            clock: ManualClock(), retryPause: .zero)
        await store.load()
        return store
    }

    // Spec: "What you did is the question … Call 20", whatever the suggestion was (a text here). Break: the suggestion
    // kept instead (10 stars, or its bubble's done route), or the bubble still on Today.
    @Test func calledPaysACallAndTheBubbleLeaves() async throws {
        let transport = FakeServer([Self.today(open: true), Self.called, Self.today(open: false)])
        let store = await store(transport)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call)
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/friends/leo/caught-up" }?.1)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: String])
        #expect(body["countsAs"] == "call")
        #expect(UUID(uuidString: try #require(body["id"])) != nil)
        #expect(store.pill?.kind == .done(.call, "Leo", stars: 20, keptYourWord: 0))
        #expect(store.board?.days.first?.open.isEmpty == true)
    }

    // Undo takes back the catch-up it made, never the suggestion's bubble. Break: Undo sent for "due", which the server
    // refuses, so the stars and the bubble stay as they were.
    @Test func undoTakesBackWhatItMade() async throws {
        let transport = FakeServer([Self.today(open: true), Self.called, Self.today(open: false)])
        let store = await store(transport)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call)
        #expect(store.pill?.undo?.bubbleId == "made")
        #expect(store.pill?.undo?.changeId == "change-1")
        #expect(store.pill?.undo?.stars == 20)
    }

    // A tap with no answer: the bubble is back, and Try again sends the very same catch-up. Break: a second id on Try
    // again, which logs Leo twice when the first one had gone through.
    @Test func tryAgainSendsTheSameCatchUp() async throws {
        let transport = FakeServer([
            // A save tries three times by itself before it says it couldn't.
            Self.today(open: true), .offline, .offline, .offline, Self.called, Self.today(open: false),
        ])
        let store = await store(transport)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call)
        #expect(store.pill?.kind == .couldntSave)
        #expect(store.board?.days.first?.open.first?.id == "due")
        await store.tryAgain()
        let ids = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/friends/leo/caught-up" }.map(\.1)
        #expect(ids.count == 4)
        #expect(Set(ids).count == 1)
    }
}

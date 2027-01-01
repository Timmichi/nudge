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

    private static let called = called(streak: "null")
    private static func called(streak: String) -> FakeServer.Answer {
        .json(
            .created,
            #"{"bubble":{"id":"made","kind":"caught_up","nudgeType":null,"text":"Caught up with Leo","details":"","#
                + #""countsAs":"call","stars":20,"day":"2026-12-30","time":null,"state":"done","label":"Caught up","#
                + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
                + #""makesUpForBubbleId":null,"friends":[]},"stars":{"kind":20,"keptYourWord":0,"noneBecause":null},"#
                + #""starTotal":360,"changeId":"change-1","#
                + #""rhythmRenewed":[{"friendId":"leo","shortName":"Leo 🎸","nextDueOn":"2027-01-13"}],"stillWant":null,"streak":\#(streak)}"#
        )
    }

    private func store(
        _ transport: FakeServer, clock: ManualClock = ManualClock(), showUps: ShowUpMemory = ShowUpMemory()
    ) async -> TodayStore {
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }),
            clock: clock, retryPause: .zero, showUps: showUps)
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

    // Spec, "Logging an earlier day": it counts on the day it happened, and the flame goes to what it would have been.
    // Break: the day dropped, so Wednesday's call counts today and the miss stays; or nothing said once it's saved.
    @Test func anEarlierDayIsSentAndSaysWhereTheFlameIs() async throws {
        let moved = Self.called(streak: #"{"days":23,"wentUp":{"from":22,"to":23,"milestone":null}}"#)
        let transport = FakeServer([Self.today(open: true), moved, Self.today(open: false)])
        let clock = ManualClock()
        let store = await store(transport, clock: clock)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call, on: "2026-12-29")
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/friends/leo/caught-up" }?.1)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: String])
        #expect(body["day"] == "2026-12-29")
        // Once Undo is gone.
        await clock.waitForSleepers(2)
        clock.advance(by: NudgeMotion.undoWindow)
        await store.renewing?.value
        #expect(store.pill?.kind == .renewed("Your flame is at 23 · Leo is due Jan 13"))
    }

    // Spec 007, "Welcome back": back from Call Leo, done catches you up by a call, though the suggestion is a text.
    // Break: the call forgotten on the way, so it saves a text (10 stars), or the suggestion done on its own route.
    @Test func backFromCallingADueFriendSavesACall() async throws {
        let transport = FakeServer([Self.today(open: true), Self.called, Self.today(open: false)])
        let defaults = try #require(UserDefaults(suiteName: "CatchUpTests-\(UUID().uuidString)"))
        let store = await store(transport, showUps: ShowUpMemory(defaults: defaults))
        let now = Date.now
        store.sheet = .showUp("due", as: .call)
        store.leftForShowUp("due", as: .call, friendIds: ["leo"], now: now)
        store.wentAway()
        store.askWelcomeBack(now: now)
        guard case .welcomeBack(let waiting)? = store.sheet else {
            Issue.record("Nothing asked how the call went")
            return
        }
        let showUp = try #require(store.board?.showUp(waiting.bubbleId, as: waiting.kind))
        #expect(showUp.title == "Call Leo")
        #expect(showUp.spokenLine == "Call · 20 stars")
        await store.finish(showUp, friendIds: waiting.friendIds)
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/friends/leo/caught-up" }?.1)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: String])
        #expect(body["countsAs"] == "call")
    }

    // Spec 007, "The API": a catch-up ends the draft on "Catch up with Leo". Break: Undo bringing the bubble back with
    // the message you already sent.
    @Test func catchingUpEndsTheDraft() async throws {
        let store = await store(FakeServer([Self.today(open: true), Self.called, Self.today(open: false)]))
        store.drafts["due leo"] = TextDraftDesk(
            api: store.api, bubble: "due", friend: "leo", clock: store.clock, retryPause: .zero)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call)
        #expect(store.drafts.isEmpty)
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

    // Spec 020, "Saving": a catch-up with no answer waits on this phone, and goes with the same id before Today is read
    // again. Break: the bubble coming back, or a new id, which logs Leo twice when the first one had gone through.
    @Test func aCatchUpWithNoAnswerIsSentAgainAsItWas() async throws {
        let transport = FakeServer([
            // A save tries three times by itself before it waits.
            Self.today(open: true), .offline, .offline, .offline, Self.called, Self.today(open: false),
        ])
        let store = await store(transport)
        await store.caughtUp(try #require(store.board?.days.first?.open.first), by: .call)
        #expect(store.pill?.kind != .couldntSave)
        #expect(store.board?.days.first?.open.isEmpty == true)
        await store.load()
        let ids = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/friends/leo/caught-up" }.map(\.1)
        #expect(ids.count == 4)
        #expect(Set(ids).count == 1)
    }
}

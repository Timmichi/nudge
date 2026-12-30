import Foundation
import Testing

@testable import Nudge

/// Did it and Skip with no connection (specs/020-offline, "Saving"): kept on the phone, sent later as they were
/// tapped, and taken back with Undo.
@MainActor struct WaitingChangesTests {
    private let clock = ManualClock()
    private let server = FakeServer([])
    private let defaults = UserDefaults(suiteName: "waiting-\(UUID().uuidString)")!

    /// Today with 100 stars and the promises and nudges named ("n…" is a nudge), 80 stars each.
    private static func today(_ ids: [String], total: Int = 100) -> FakeServer.Answer {
        let bubbles = ids.map { id in
            let nudge = id.hasPrefix("n")
            return
                #"{"id":"\#(id)","kind":"\#(nudge ? "nudge" : "promise")","nudgeType":\#(nudge ? #""rhythm""# : "null"),"#
                + #""text":"Basketball","details":"","countsAs":"meet_up","stars":80,"day":"2026-12-08","time":null,"#
                + #""state":"open","label":"Promise","line":null,"place":null,"firstDay":"2026-12-08","#
                + #""keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
                + #""friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"friend":null}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":["#
                + bubbles.joined(separator: ",") + #"],"friends":[],"done":0,"total":2}],"#
                + #""stars":{"total":\#(total),"week":0,"weekLimit":400},"streak":null}"#)
    }

    private static func kept(_ id: String) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"bubble":\#(bubble(id)),"stars":{"kind":80,"keptYourWord":0},"starTotal":180,"#
                + #""changeId":"change-\#(id)","rhythmRenewed":[],"stillWant":null}"#)
    }

    private static func bubble(_ id: String) -> String {
        #"{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
            + #""stars":80,"day":"2026-12-08","time":null,"state":"done","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-08","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]}"#
    }

    /// The app opened: a store with this phone's list, and Today read.
    private func opened() async -> TodayStore {
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }),
            clock: clock, retryPause: .zero, waiting: UnsentList(key: "changes-ana", defaults: defaults))
        await store.load()
        return store
    }

    private func item(_ store: TodayStore, _ id: String) throws -> TodayBoard.Item {
        try #require(store.board?.days.first?.open.first { $0.id == id })
    }

    private func open(_ store: TodayStore) -> [String]? { store.board?.days.first?.open.map(\.id) }

    private func sent(to path: String) -> [[String: AnyHashable]] {
        zip(server.requests, server.bodies).compactMap { request, body in
            guard request.path == path else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: AnyHashable]
        }
    }

    // Spec, "Saving": done with no connection, the bubble leaves, its stars show, and nothing asks to try again. After
    // a restart it goes out before Today is read, with the same id and the time of the tap, and counts once. Break: the
    // bubble coming back, the change lost with the app, a new id, or the time it was sent in place of the tap's.
    @Test func didItWithNoConnectionIsSentAfterARestart() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        let tapped = Date.now
        await store.keep(try #require(item(store, "p1").promise))
        #expect(open(store) == ["p2"])
        #expect(store.starTotal == 180)
        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 0))
        try await Task.sleep(for: .milliseconds(1100))

        server.today = Self.today(["p2"], total: 180)
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        let again = await opened()
        #expect(open(again) == ["p2"])
        #expect(again.starTotal == 180)
        let tries = sent(to: "/v1/bubbles/p1/done")
        #expect(tries.count == 4)
        #expect(Set(tries.map { $0["actionId"] }).count == 1)
        #expect(Set(tries.map { $0["madeAt"] }).count == 1)
        let madeAt = try #require(tries.last?["madeAt"] as? String)
        let sentTime = try #require(
            try? Date.ISO8601FormatStyle(includingFractionalSeconds: madeAt.contains(".")).parse(madeAt))
        #expect(abs(sentTime.timeIntervalSince(tapped)) < 1)
        #expect(server.requests.last?.path == "/v1/today")

        // Answered, so nothing is left to send.
        _ = await opened()
        #expect(sent(to: "/v1/bubbles/p1/done").count == 4)
    }

    // Still no connection after a restart, and Today comes from a server that hasn't heard: the bubble stays gone and
    // its stars stay counted. Break: the list forgotten by the board, so what you did shows as not done.
    @Test func aWaitingChangeStaysDoneOnTodayReadWithoutIt() async throws {
        server.today = Self.today(["p1", "n1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        await store.skip(try #require(item(store, "n1").answering(on: "2026-12-08")))
        #expect(store.pill?.kind == .note("Skipped", detail: "Basketball"))
        let again = await opened()
        #expect(open(again) == [])
        #expect(again.starTotal == 180)
    }

    // Spec: "Undo on a waiting change takes it off the list". Break: the bubble left gone, or the change sent anyway.
    @Test func undoTakesAWaitingChangeOffTheList() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        await store.undo(try #require(store.pill?.undo))
        #expect(open(store) == ["p1"])
        #expect(store.starTotal == 100)
        let tries = sent(to: "/v1/bubbles/p1/done").count
        _ = await opened()
        #expect(sent(to: "/v1/bubbles/p1/done").count == tries)
    }

    // The connection dropped between the send and its answer, so the server may have it: Undo asks which change it was,
    // with the same id, and undoes that. Break: Undo only on the phone, so the bubble is done again on the next read.
    @Test func undoReachesAServerThatMayHaveIt() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.answers = [.json(.serviceUnavailable, "{}"), .offline, .offline]
        await store.keep(try #require(item(store, "p1").promise))
        let undo = try #require(store.pill?.undo)
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        server.then(.json(.ok, Self.bubble("p1")), for: "/v1/bubbles/p1/undo")
        await store.undo(undo)
        #expect(sent(to: "/v1/bubbles/p1/undo").map { $0["changeId"] } == ["change-p1"])
        #expect(Set(sent(to: "/v1/bubbles/p1/done").map { $0["actionId"] }).count == 1)
        #expect(open(store) == ["p1"])
        #expect(store.starTotal == 100)
    }

    // Spec: "one stuck change never holds up the rest", and a no puts the screen back and says why. Break: the list
    // stopping at the first that fails, or a refused change staying hidden or sent for ever.
    @Test func oneStuckChangeDoesntHoldUpTheRest() async throws {
        server.today = Self.today(["p1", "p2", "p3"])
        let store = await opened()
        for id in ["p1", "p2", "p3"] { await store.keep(try #require(item(store, id).promise)) }
        #expect(store.starTotal == 340)
        server.then(.json(.serviceUnavailable, "{}"), for: "/v1/bubbles/p1/done")
        server.then(.json(.conflict, #"{"error":"not_open"}"#), for: "/v1/bubbles/p2/done")
        server.then(Self.kept("p3"), for: "/v1/bubbles/p3/done")
        server.today = Self.today(["p1", "p2"], total: 180)
        await store.load()
        #expect(open(store) == ["p2"])
        #expect(store.starTotal == 260)
        #expect(
            store.pill?.kind
                == .note("Couldn't save that", detail: "It was already answered.", sentence: true))
    }

    // A sign-in that ended isn't a no: the change waits for the same account. Break: a 401 dropping what you did.
    @Test func aSignInThatEndedKeepsTheChange() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.answers = [.json(.unauthorized, #"{"error":"unauthorized"}"#)]
        await store.keep(try #require(item(store, "p1").promise))
        #expect(open(store) == [])
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.map(\.bubbleId) == ["p1"])
    }

    // Signing out leaves nothing of yours on the phone. Break: the next person's phone sending your Did it.
    @Test func signingOutForgetsWhatsWaiting() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        store.forgetWaiting()
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }
}

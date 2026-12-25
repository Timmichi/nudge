import Foundation
import Testing

@testable import Nudge

/// What Nudge knows, from the chat's menu (spec 010, "The menu"), against a fake server.
@MainActor struct KnowsStoreTests {
    private static let two = """
        {"you":[{"lineId":"n1","text":"Vegetarian","from":"notes","day":"2026-12-03","by":"you"},\
        {"lineId":"n2","text":"Free on Tuesdays","from":"notes","day":"2026-11-30","by":"nudge"}],\
        "friends":[{"friendId":"f1","count":6,"newest":"Leaving for Indonesia in March"}]}
        """
    /// PATCH /v1/notes/lines/:id saying yes: the note's page.
    private static let yes = FakeServer.Answer.json(
        .ok, #"{"day":"2026-12-03","title":"","version":"v1","lines":[]}"#)

    private let clock = ManualClock()

    /// A store with both facts read, and the server its changes go to.
    private func loaded(_ answers: FakeServer.Answer...) async -> (KnowsStore, FakeServer) {
        let server = FakeServer([.json(.ok, Self.two)] + answers)
        let store = KnowsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), clock: clock)
        await store.load()
        #expect(store.you.map(\.lineId) == ["n1", "n2"])
        return (store, server)
    }

    /// The changes sent: "n1 removed".
    private func sent(_ server: FakeServer) throws -> [String] {
        try zip(server.requests, server.bodies).filter { $0.0.method == .patch }.map { request, body in
            let known = try JSONDecoder().decode([String: String].self, from: Data(body.utf8))["known"]
            return "\(request.path?.split(separator: "/").last ?? "") \(known ?? "")"
        }
    }

    /// × marks the fact's line, and the pill waits for the server's yes. Break: a pill that says Nudge won't use it
    /// before the server knows, or the fact still listed under it.
    @Test func thePillWaitsForTheServersYes() async throws {
        let slow = FakeServer.Held(Self.yes)
        let (store, server) = await loaded(.held(slow))
        async let removed: Void = store.remove("n1")
        await slow.sent()
        #expect(store.you.map(\.lineId) == ["n2"])
        #expect(store.wontUse.pill == nil)
        slow.release()
        await removed
        #expect(store.wontUse.pill?.fact.lineId == "n1")
        #expect(try sent(server) == ["n1 removed"])
    }

    /// Offline nothing is marked. Break: a fact that looks removed but isn't, or a pill saying it was.
    @Test func aFactThatCouldntBeRemovedComesBack() async {
        let (store, _) = await loaded(.offline)
        await store.remove("n1")
        #expect(store.you.map(\.lineId) == ["n1", "n2"])
        #expect(store.wontUse.pill == nil)
        #expect(store.wontUse.problem == "Couldn't remove that. Check your connection, then try again.")
    }

    /// Undo puts a fact back in its place, as whose it was. Break: one you added coming back as Nudge's, or the reverse.
    @Test(arguments: [("n1", "you"), ("n2", "allowed")])
    func undoPutsItBackAsWhoseItWas(_ line: String, _ known: String) async throws {
        let (store, server) = await loaded(Self.yes, Self.yes)
        await store.remove(line)
        await store.wontUse.undo()
        #expect(store.you.map(\.lineId) == ["n1", "n2"])
        #expect(store.wontUse.pill == nil)
        #expect(try sent(server) == ["\(line) removed", "\(line) \(known)"])
    }

    /// Undo that didn't get through: the line is still marked. Break: the fact shown as if Nudge used it again, or no
    /// second way to undo.
    @Test func anUndoThatDidntGetThroughKeepsThePill() async {
        let (store, _) = await loaded(Self.yes, .offline)
        await store.remove("n1")
        await store.wontUse.undo()
        #expect(store.you.map(\.lineId) == ["n2"])
        #expect(store.wontUse.pill?.fact.lineId == "n1")
        #expect(store.wontUse.problem == "Couldn't reach Nudge. Check your connection, then try again.")
    }

    /// × twice on one fact, then on the other, before the first answer. Break: the same line sent twice, the second sent
    /// before the first is answered, or the pill left on the first.
    @Test func quickTapsAreSentOnceEachInOrder() async throws {
        let slow = FakeServer.Held(Self.yes)
        let (store, server) = await loaded(.held(slow), Self.yes)
        async let first: Void = store.remove("n1")
        await slow.sent()
        async let again: Void = store.remove("n1")
        async let second: Void = store.remove("n2")
        #expect(await eventually { store.you.isEmpty })
        #expect(try sent(server) == ["n1 removed"])
        slow.release()
        _ = await (first, again, second)
        #expect(try sent(server) == ["n1 removed", "n2 removed"])
        #expect(store.wontUse.pill?.fact.lineId == "n2")
    }

    /// × again while a slow Undo is out, and neither gets through. Break: the fact back in the list while its line is
    /// still marked on the server.
    @Test func aLineStillMarkedStaysOffTheList() async {
        let slow = FakeServer.Held(.offline)
        let (store, _) = await loaded(Self.yes, .held(slow), .offline)
        await store.remove("n1")
        async let undone: Void = store.wontUse.undo()
        await slow.sent()
        async let removed: Void = store.remove("n1")
        #expect(await eventually { store.you.map(\.lineId) == ["n2"] })
        slow.release()
        _ = await (undone, removed)
        #expect(store.you.map(\.lineId) == ["n2"])
    }

    /// Undo on the first fact while × on the second is still out, and the Undo doesn't get through. Break: the second
    /// fact's Undo gone at once, with the first one's pill in its place.
    @Test func aFailedUndoLeavesTheNewerPill() async {
        let slow = FakeServer.Held(Self.yes)
        let (store, _) = await loaded(Self.yes, .held(slow), .offline)
        await store.remove("n1")
        async let removed: Void = store.remove("n2")
        await slow.sent()
        async let undone: Void = store.wontUse.undo()
        #expect(await eventually { store.you.map(\.lineId) == ["n1"] })
        slow.release()
        _ = await (removed, undone)
        #expect(store.you.isEmpty)
        #expect(store.wontUse.pill?.fact.lineId == "n2")
    }

    /// Break: "Couldn't reach Nudge" still showing beside the pill of a later change that got through.
    @Test func aChangeThatGetsThroughClearsTheProblem() async {
        let slow = FakeServer.Held(.offline)
        let (store, _) = await loaded(Self.yes, .held(slow), Self.yes)
        await store.remove("n1")
        async let undone: Void = store.wontUse.undo()
        await slow.sent()
        async let removed: Void = store.remove("n2")
        #expect(await eventually { store.you.map(\.lineId) == ["n1"] })
        slow.release()
        _ = await (undone, removed)
        #expect(store.wontUse.pill?.fact.lineId == "n2")
        #expect(store.wontUse.problem == nil)
    }

    /// The fact's note was deleted on another phone. Break: the connection blamed, and an Undo that can never work.
    @Test func aFactWhoseNoteIsGoneStaysGone() async {
        let (store, _) = await loaded(Self.yes, .json(.notFound, #"{"error":"not_found"}"#))
        await store.remove("n1")
        await store.wontUse.undo()
        #expect(store.you.map(\.lineId) == ["n2"])
        #expect(store.wontUse.pill == nil)
        #expect(store.wontUse.problem == nil)
    }

    /// Break: Undo still offered after its 6 seconds.
    @Test func thePillGoesAfterSixSeconds() async {
        let (store, _) = await loaded(Self.yes)
        await store.remove("n1")
        await clock.waitForSleepers()
        clock.advance(by: .seconds(6))
        #expect(await eventually { store.wontUse.pill == nil })
        #expect(store.you.map(\.lineId) == ["n2"])
    }

    @Test func theSourceNamesItsDay() { #expect(KnowsStore.source("2026-12-03") == "From your notes · Dec 3") }
}

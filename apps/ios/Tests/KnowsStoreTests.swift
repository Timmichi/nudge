import Foundation
import Testing

@testable import Nudge

/// What Nudge knows, from the chat's menu (spec 010, "The menu"), against a fake server.
@MainActor struct KnowsStoreTests {
    private static let two = """
        {"you":[{"lineId":"n1","text":"Vegetarian","from":"notes","day":"2026-12-03"},\
        {"lineId":"n2","text":"Free on Tuesdays","from":"notes","day":"2026-11-30"}],\
        "friends":[{"friendId":"f1","count":6,"newest":"Leaving for Indonesia in March"}]}
        """

    private func store(_ answers: [FakeServer.Answer]) -> KnowsStore {
        KnowsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer(answers),
                accessToken: { realToken }))
    }

    /// × takes the fact away; if the server didn't get it, it comes back in its place with a line. Break: a fact that
    /// looks removed but isn't.
    @Test func aFactThatCouldntBeRemovedComesBack() async {
        let store = store([.json(.ok, Self.two), .json(.internalServerError, "{}")])
        await store.load()
        #expect(store.known?.friends.first?.count == 6)
        await store.remove("n1")
        #expect(store.known?.you.map(\.lineId) == ["n1", "n2"])
        #expect(store.problem != nil)
    }

    @Test func theSourceNamesItsDay() { #expect(KnowsStore.source("2026-12-03") == "From your notes · Dec 3") }
}

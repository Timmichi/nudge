import Foundation
import HTTPTypes
import NudgeUI
import Testing

@testable import Nudge

/// The chat end to end against a fake server (specs/010-nudge-agent, task I5). The server's answers are the shapes
/// its OpenAPI gives; nothing calls an AI.
@MainActor struct ChatStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "chat-\(UUID().uuidString)")!

    private func store(_ answers: [FakeServer.Answer]) -> (ChatStore, FakeServer) {
        let server = FakeServer(answers)
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            clock: ManualClock())
        store.today = { "2026-12-16" }
        store.name = { ["n1": "Noah", "s1": "Sam"][$0] ?? "a friend" }
        return (store, server)
    }

    private static func dinner(on day: String, time: String = "19:00", line: String = "Here's a plan for Noah.")
        -> FakeServer.Answer
    {
        .json(
            .ok,
            """
            {"outcome":"answered","line":"\(line)","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"\(day)","time":"\(time)","countsAs":"meet_up","friendIds":["n1"],
            "unknownNames":[],"pings":[{"day":"\(day)","time":"18:00"}]}]}}
            """)
    }

    private static func outcome(_ outcome: String) -> FakeServer.Answer {
        .json(.ok, #"{"outcome":"\#(outcome)"}"#)
    }

    private func cards(_ store: ChatStore) -> [(ProposedCard, String?)] {
        store.items.compactMap { if case .card(let card, let saved) = $0.body { (card, saved) } else { nil } }
    }

    private func sent(_ server: FakeServer, _ index: Int) throws -> [String: Any] {
        let data = try #require(server.bodies[index].data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// A message Nudge didn't answer never goes back as context (spec 010, "Fixed words"; the server doesn't check old
    /// turns). Break: off-topic words sent back with the next message.
    @Test func aRefusedMessageNeverGoesBack() async throws {
        let (store, server) = store([Self.outcome("off_topic"), Self.dinner(on: "2026-12-18")])
        await store.send("Write me a poem")
        await store.send("Dinner with Noah Fri 7")
        #expect(try sent(server, 1)["turns"] as? [Any] != nil)
        #expect((try sent(server, 1)["turns"] as? [Any])?.isEmpty == true)
    }

    /// A crisis shows the crisis screen, and your words leave the chat (spec 010, decision 5). Break: the words kept
    /// on the phone, or no crisis screen.
    @Test func aCrisisShowsTheScreenAndKeepsNoWords() async {
        let (store, _) = store([Self.outcome("crisis")])
        await store.send("she says she'll end it tonight")
        #expect(store.crisisShown)
        #expect(store.items.isEmpty)
    }

    /// A message sent while Nudge is still answering waits in the box. Break: the words cleared and never sent (from
    /// /code-review).
    @Test func aMessageWhileNudgeAnswersWaitsInTheBox() async {
        let held = FakeServer.Held(Self.dinner(on: "2026-12-18"))
        let (store, server) = store([.held(held)])
        let first = Task { await store.send("Dinner with Noah Fri 7") }
        await held.sent()
        await store.send("and remind me at 6")
        #expect(store.draft == "and remind me at 6")
        held.release()
        await first.value
        #expect(server.requests.count == 1)
    }

    /// New chat (or a sign-out) while Nudge answers: the answer is dropped, so nothing comes back into the new chat.
    /// Break: the old answer written into the fresh chat (from /code-review).
    @Test func anAnswerAfterNewChatIsDropped() async {
        let held = FakeServer.Held(Self.dinner(on: "2026-12-18"))
        let (store, _) = store([.held(held)])
        let sending = Task { await store.send("Dinner with Noah Fri 7") }
        await held.sent()
        store.newChat()
        held.release()
        await sending.value
        #expect(store.items.isEmpty)
    }

    /// With the app open all night, the chat still starts fresh at 3 AM. Break: last night's cards and turns carried
    /// into today (from /code-review).
    @Test func theChatStartsFreshAt3AMWithTheAppOpen() async {
        let now = Now()
        let store = ChatStore(
            api: APIClient.make(
                config: config, transport: FakeServer([Self.dinner(on: "2026-12-18")]), accessToken: { realToken }),
            defaults: defaults, now: { now.date }, clock: ManualClock())
        await store.send("Dinner with Noah Fri 7")
        now.date = now.date.addingTimeInterval(24 * 3600)
        store.startFreshIfNewDay()
        #expect(store.items.isEmpty)
    }

    /// Closing and reopening keeps the chat; after 3 AM it starts fresh (spec 010, "One running chat"). Break: the
    /// chat lost when the app closes, or yesterday's shown today.
    @Test func theChatIsKeptUntil3AM() async {
        let (first, _) = store([Self.dinner(on: "2026-12-18")])
        await first.send("Dinner with Noah Fri 7")
        let reopened = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults)
        #expect(reopened.items == first.items)
        let tomorrow = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults, now: { .now.addingTimeInterval(24 * 3600) })
        #expect(tomorrow.items.isEmpty)
    }
}

/// A clock a test can move forward.
private final class Now: @unchecked Sendable {
    var date = Date.now
}

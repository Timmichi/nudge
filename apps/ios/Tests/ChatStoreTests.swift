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

    /// I5's example: "make it Sunday" changes the same card, says so under your words, and Undo brings Friday back.
    /// The second message carries the first and the card as turns, so Nudge knows what "it" is. Break: a new card for
    /// the change, the card not sent back, or Undo leaving Sunday.
    @Test func makeItSundayChangesTheSameCardAndUndoBringsFridayBack() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20", line: "Moved it.")])
        await store.send("Dinner with Noah Fri 7, remind me at 6")
        await store.send("make it Sunday")

        #expect(cards(store).count == 1)
        #expect(cards(store).first?.0.day == "2026-12-20")
        let turns = try #require(try sent(server, 1)["turns"] as? [[String: String]])
        #expect(turns.first == ["from": "you", "text": "Dinner with Noah Fri 7, remind me at 6"])
        #expect(turns.last?["from"] == "nudge")
        #expect(
            turns.last?["text"]?.contains(#"promise: "Dinner with Noah", with Noah, on 2026-12-18 at 19:00"#) == true)

        let you = try #require(store.items.last { if case .you = $0.body { true } else { false } })
        guard case .you(_, _, let change?) = you.body else {
            Issue.record("no change line")
            return
        }
        #expect(change.words == "Moved to Sun 20")
        store.undo(you.id)
        #expect(cards(store).first?.0.day == "2026-12-18")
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

    /// Undo on an older change line, after a newer change to the same card, leaves the card and says why. Break:
    /// Sunday's Undo silently dropping the 8 PM change (from the Claude review).
    @Test func undoWaitsForTheNewestChange() async throws {
        let (store, _) = store([
            Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20"), Self.dinner(on: "2026-12-20", time: "20:00"),
        ])
        await store.send("Dinner with Noah Fri 7")
        await store.send("make it Sunday")
        await store.send("at 8")
        let sunday = try #require(
            store.items.first { if case .you("make it Sunday", _, _) = $0.body { true } else { false } })
        store.undo(sunday.id)
        #expect(cards(store).first?.0.time == "20:00")
        #expect(store.items.last?.body == .nudge(line: ChatWords.changedSince, fromAI: false, turn: nil))
    }

    /// Two cards for Noah in one answer are two cards. Break: the second card overwriting the first (from
    /// /code-review).
    @Test func twoCardsForOneFriendInOneAnswerStayTwo() async {
        let (store, _) = store([
            .json(
                .ok,
                """
                {"outcome":"answered","line":"Two plans.","answer":{"kind":"cards","cards":[
                {"kind":"promise","what":"Dinner with Noah","day":"2026-12-18","countsAs":"meet_up","friendIds":["n1"],
                "unknownNames":[]},
                {"kind":"promise","what":"Coffee with Noah","day":"2026-12-20","countsAs":"meet_up","friendIds":["n1"],
                "unknownNames":[]}]}}
                """)
        ])
        await store.send("Dinner with Noah Friday and coffee with Noah Sunday")
        #expect(cards(store).map(\.0.what) == ["Dinner with Noah", "Coffee with Noah"])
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

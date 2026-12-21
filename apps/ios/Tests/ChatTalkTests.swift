import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Talk first in the chat (specs/010-nudge-agent, "Talk first, save when you're ready"; board row "talk first, save
/// when you're ready"), against a fake server. Nothing calls an AI.
@MainActor struct ChatTalkTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "chat-talk-\(UUID().uuidString)")!

    private func store(_ answers: [FakeServer.Answer]) -> (ChatStore, FakeServer) {
        let server = FakeServer(answers)
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            clock: ManualClock())
        store.today = { "2026-12-21" }
        store.name = { ["p1": "Priya"][$0] ?? "a friend" }
        return (store, server)
    }

    private static func talk(_ line: String, offer: String = "") -> FakeServer.Answer {
        .json(.ok, #"{"outcome":"answered","line":"\#(line)","answer":{"kind":"talk","cards":[\#(offer)]}}"#)
    }

    private static let dinner = """
        {"kind":"promise","what":"Dinner to celebrate the new job","details":"The Thai place on Valencia",
        "day":"2026-12-26","time":"19:00","countsAs":"meet_up","friendIds":["p1"],"unknownNames":[],"pings":[]}
        """

    private func cards(_ store: ChatStore) -> [(id: UUID, card: ProposedCard)] {
        store.items.compactMap { if case .card(let card, nil) = $0.body { ($0.id, card) } else { nil } }
    }

    private func sentTurns(_ server: FakeServer, _ index: Int) throws -> [[String: String]] {
        let data = try #require(server.bodies[index].data(using: .utf8))
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(body["turns"] as? [[String: String]])
    }

    /// The board's "talking it over": Nudge's own words with the AI tag, and no card. Break: the reply dropped as an
    /// answer the app can't read, or shown as the app's own line with no AI tag.
    @Test func talkShowsNudgesOwnWords() async throws {
        let (store, _) = store([Self.talk("That's big news. Are you thinking a night out, or a small gift?")])
        await store.send("Priya got the Figma job!! I want to do something for her")

        let said = store.items.compactMap {
            if case .nudge(let line, let fromAI, _) = $0.body { (line, fromAI) } else { nil }
        }
        #expect(said.map(\.0) == ["That's big news. Are you thinking a night out, or a small gift?"])
        #expect(said.first?.1 == true)
        #expect(cards(store).isEmpty)
    }

    /// The board's "the offer" and "not now": the offered card shows under Nudge's question; Not now keeps it, marked,
    /// and the next message tells Nudge it was turned down, so Nudge doesn't offer it again. Break: Not now removing the
    /// card (Promise it there can still save it), or Nudge never told.
    @Test func notNowKeepsTheCardAndTellsNudge() async throws {
        let (store, server) = store([
            Self.talk("Saturday works. Make it a promise for Sat?", offer: Self.dinner),
            Self.talk("A sketchbook, since you wrote she draws on weekends."),
        ])
        await store.send("oh yes. maybe saturday?")
        let offered = try #require(cards(store).first)
        #expect(offered.card.offered == true)
        #expect(offered.card.notNow != true)

        store.leaveOffer(offered.id)
        #expect(cards(store).first?.card.notNow == true)

        await store.send("ok. what about a gift too?")
        let nudgeTurn = try #require(try sentTurns(server, 1).last { $0["from"] == "nudge" })
        #expect(nudgeTurn["text"]?.contains(#"promise: "Dinner to celebrate the new job""#) == true)
        #expect(nudgeTurn["text"]?.hasSuffix(", not now") == true)
    }

    /// Fixed words, talk first: "I can only talk about your friends and plans." Break: the old line that lists jobs.
    @Test func offTopicSaysWhatNudgeTalksAbout() async throws {
        let (store, _) = store([.json(.ok, #"{"outcome":"off_topic"}"#)])
        await store.send("what's the capital of Peru?")

        let said = store.items.compactMap { if case .nudge(let line, _, _) = $0.body { line } else { nil } }
        #expect(said == ["I can only talk about your friends and plans."])
    }
}

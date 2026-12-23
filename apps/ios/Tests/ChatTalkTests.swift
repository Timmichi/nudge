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

    private func sent(_ server: FakeServer, _ index: Int) throws -> [String: Any] {
        let data = try #require(server.bodies[index].data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func sentTurns(_ server: FakeServer, _ index: Int) throws -> [[String: String]] {
        try #require(try sent(server, index)["turns"] as? [[String: String]])
    }

    private func sentCards(_ server: FakeServer, _ index: Int) throws -> [[String: Any]] {
        try #require(try sent(server, index)["cards"] as? [[String: Any]])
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

    /// The board's "talking it over": the days of the notes Nudge's words used, as chips under its reply (T6), worded as
    /// the board words them. Break: the days dropped from the answer, or shown as the server's dates.
    @Test func talkShowsTheDaysOfTheNotesItUsed() async throws {
        let (store, _) = store([
            .json(
                .ok,
                #"{"outcome":"answered","line":"She's vegetarian.","answer":{"kind":"talk","cards":[],"notes":["2026-12-14","2026-12-02"]}}"#
            )
        ])
        await store.send("anything food-wise for Priya?")

        let line = try #require(store.items.first { if case .nudge = $0.body { true } else { false } })
        #expect(ChatWords.noteDays(line) == ["Mon, Dec 14", "Wed, Dec 2"])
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
        let told = try #require(try sentTurns(server, 1).last)
        #expect(told["from"] == "you")
        #expect(told["text"]?.hasPrefix(#"not now: promise: "Dinner to celebrate the new job""#) == true)
    }

    /// From /code-review: an offer whose save didn't go through can still be turned down, and then reads "Not saved".
    /// Break: "Couldn't save" staying in the buttons' place after Not now.
    @Test func notNowTakesTheProblemOff() async throws {
        let (store, _) = store([
            Self.talk("Saturday works. Make it a promise for Sat?", offer: Self.dinner),
            .json(.badRequest, #"{"error":"bad_request"}"#),
        ])
        await store.send("oh yes. maybe saturday?")
        let offered = try #require(cards(store).first)
        await store.save(offered.id, savedWords: "Promised")
        #expect(store.problems[offered.id] == ChatWords.couldntSave)

        store.leaveOffer(offered.id)
        #expect(store.problems[offered.id] == nil)
        #expect(cards(store).first?.card.notNow == true)
    }

    /// From /code-review: Not now still reaches Nudge after the card was changed in place ("make it Sunday"), and after
    /// Nudge offers the same card again; and Undo still works after Not now. Break: the turned-down offer lost from the
    /// turns, or Undo saying "That card changed again since" when nothing did.
    @Test func notNowSurvivesChangesAndUndo() async throws {
        let sunday = Self.dinner.replacingOccurrences(of: "2026-12-26", with: "2026-12-27")
        let (store, server) = store([
            Self.talk("Saturday works. Make it a promise for Sat?", offer: Self.dinner),
            .json(
                .ok,
                #"{"outcome":"answered","line":"Here's the plan for Sun.","answer":{"kind":"cards","cards":[\#(sunday)]}}"#
            ),
            Self.talk("Fair enough. Want to look at gifts?", offer: sunday),
            Self.talk("A sketchbook, since you wrote she draws on weekends."),
        ])
        await store.send("oh yes. maybe saturday?")
        await store.send("make it Sunday")
        let offered = try #require(cards(store).first)
        store.leaveOffer(offered.id)
        await store.send("hmm, not sure about dinner")
        #expect(cards(store).first?.card.notNow == true)
        await store.send("ok. what about a gift too?")
        let told = try sentTurns(server, 3).filter { $0["text"]?.contains("not now") == true }
        #expect(told.count == 1)
        #expect(told.first?["text"]?.contains("on 2026-12-27") == true)

        let change = try #require(store.items.first { if case .you(_, _, _?) = $0.body { true } else { false } })
        store.undo(change.id)
        #expect(cards(store).first?.card.day == "2026-12-26")
        #expect(cards(store).first?.card.notNow == true)
    }

    /// A guess goes back with the open card, so a change by talking that leaves the day keeps its "?" (the server keeps
    /// it); once you pick the day it goes back plain. Break: the guess left off the card sent, or still sent after you
    /// picked the day.
    @Test func theGuessGoesBackWithTheOpenCard() async throws {
        let guessed = Self.dinner.replacingOccurrences(
            of: #""pings":[]"#, with: #""pings":[],"guessed":{"day":"this weekend"}"#)
        let (store, server) = store([
            Self.talk("Make it a promise for Sat?", offer: guessed), Self.talk("The Thai place is good."),
            Self.talk("Sunday it is."),
        ])
        await store.send("dinner with priya this weekend")
        await store.send("where should we go?")
        #expect(try sentCards(server, 1).first?["guessed"] as? [String: String] == ["day": "this weekend"])

        let id = try #require(cards(store).first?.id)
        store.startEditing(id, .day)
        store.pick(day: "2026-12-27")
        store.keepEdit()
        await store.send("sunday then")
        let sent = try #require(try sentCards(server, 2).first)
        #expect(sent["day"] as? String == "2026-12-27")
        #expect(sent["guessed"] == nil)
    }

    /// From /code-review: an answer that changes only the guess ("actually sometime this weekend" for the same Sat)
    /// shows the "?" on the card already there. Break: the same card kept as it was, without the "?".
    @Test func anAnswerThatOnlyGuessesShowsTheGuess() async throws {
        let guessed = Self.dinner.replacingOccurrences(
            of: #""pings":[]"#, with: #""pings":[],"guessed":{"day":"this weekend"}"#)
        let (store, _) = store([
            Self.talk("Saturday works. Make it a promise for Sat?", offer: Self.dinner),
            Self.talk("Sat still looks free. Make it a promise?", offer: guessed),
        ])
        await store.send("dinner with priya saturday")
        await store.send("actually sometime this weekend")
        #expect(cards(store).count == 1)
        #expect(cards(store).first?.card.guessedParts == [.day])
    }

    /// Fixed words, talk first: "I can only talk about your friends and plans." Break: the old line that lists jobs.
    @Test func offTopicSaysWhatNudgeTalksAbout() async throws {
        let (store, _) = store([.json(.ok, #"{"outcome":"off_topic"}"#)])
        await store.send("what's the capital of Peru?")

        let said = store.items.compactMap { if case .nudge(let line, _, _) = $0.body { line } else { nil } }
        #expect(said == ["I can only talk about your friends and plans."])
    }
}

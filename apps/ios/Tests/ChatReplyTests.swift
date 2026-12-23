import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Nudge's replies typed out, Stop, Retry and what Nudge looked at (spec 010, "How replies look", task A6), against a
/// fake server. Nothing calls an AI.
@MainActor struct ChatReplyTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "chat-reply-\(UUID().uuidString)")!
    private let clock = ManualClock()

    private func store(
        _ answers: [FakeServer.Answer], now: @escaping () -> Date = Date.init
    ) -> (ChatStore, FakeServer) {
        let server = FakeServer(answers)
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: now, clock: clock)
        store.today = { "2026-12-21" }
        return (store, server)
    }

    private static func talk(_ line: String, looked: String = "[]", cards: String = "") -> FakeServer.Answer {
        .json(
            .ok,
            #"{"outcome":"answered","line":"\#(line)","answer":{"kind":"talk","cards":[\#(cards)]},"looked":\#(looked)}"#
        )
    }

    private static let dinner = """
        {"kind":"promise","what":"Dinner with Priya","details":"","day":"2026-12-26","time":"19:00",
        "countsAs":"meet_up","friendIds":["p1"],"unknownNames":[],"pings":[]}
        """

    private static let bubble =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner with Priya","details":"","countsAs":"meet_up","#
        + #""stars":80,"day":"2026-12-26","time":"19:00","state":"open","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-26","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}"#

    private func reply(_ store: ChatStore) throws -> ChatItem {
        try #require(store.items.last { $0.isReply })
    }

    private func sent(_ server: FakeServer, _ index: Int) throws -> [String: Any] {
        let data = try #require(server.bodies[index].data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The reply types out word by word, about 40 a second, and never takes longer than 1.5 seconds. Break: the
    /// reply whole at once, slower than 40 a second on a short one, or a long one still typing after 1.5 s.
    @Test func theReplyTypesOutWithinASecondAndAHalf() async throws {
        let short = Array(repeating: "word", count: 10).joined(separator: " ")
        let long = Array(repeating: "word", count: 120).joined(separator: " ")
        let (store, _) = store([Self.talk(short), Self.talk(long)])
        await store.send("Hi")
        #expect(store.typing?.id == (try reply(store)).id)
        #expect(store.typing?.shown == 0)
        await advance(.milliseconds(25), by: .milliseconds(25), store)
        #expect(store.typing?.shown == 1, "40 words a second")
        await advance(.milliseconds(25 * 9), by: .milliseconds(25), store)
        #expect(store.typing == nil, "Ten words take a quarter second")

        await store.send("Tell me more")
        await advance(.milliseconds(1_300), by: .microseconds(12_500), store)
        #expect(store.typing != nil)
        await advance(.milliseconds(200), by: .microseconds(12_500), store)
        #expect(store.typing == nil, "Never longer than 1.5 seconds")
    }

    /// Stop while Nudge works: the answer is dropped when it comes, your message stays and isn't sent back, and the
    /// box is free. Break: the answer showing after Stop, or your message lost.
    @Test func stopDropsTheAnswer() async throws {
        let (store, server) = store([Self.talk("Sounds fun."), Self.talk("Here's a plan.")])
        let asking = Task { await store.send("Dinner with Priya") }
        while !store.cooking { await Task.yield() }
        store.stop()
        #expect(!store.busy)
        await asking.value
        #expect(!store.items.contains { $0.isReply })
        #expect(store.items.contains { $0.body == .you(text: "Dinner with Priya", answered: false, change: nil) })

        await store.send("Lunch with Sam")
        #expect((try sent(server, 1)["turns"] as? [Any])?.isEmpty ?? true, "A stopped message never goes back")
    }

    /// Retry asks again with a new action id, and the new reply takes the old one's place; the message isn't also
    /// sent as an earlier turn. Saving one of its cards takes Retry away. Break: the same action id (the server would
    /// answer the same), two replies, the message sent twice, or Retry after a save.
    @Test func retryReplacesTheNewestTalkReply() async throws {
        let (store, server) = store([
            Self.talk("Sounds fun.", cards: Self.dinner), Self.talk("How about Friday?", cards: Self.dinner),
            .json(.created, Self.bubble), .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Priya")
        let first = try reply(store)
        #expect(store.retryable == first.id)

        await store.retry()
        #expect(server.requests.count == 2)
        #expect(try sent(server, 1)["actionId"] as? String != first.actionId)
        #expect(try sent(server, 1)["text"] as? String == "Dinner with Priya")
        #expect((try sent(server, 1)["turns"] as? [Any])?.isEmpty ?? true)
        #expect(store.items.filter(\.isReply).count == 1)
        #expect(try reply(store).body == .nudge(line: "How about Friday?", fromAI: true, turn: try turn(store)))
        #expect(store.items.filter { if case .card = $0.body { true } else { false } }.count == 1)

        let card = try #require(store.items.last { if case .card = $0.body { true } else { false } })
        await store.save(card.id, savedWords: "Promised · Dinner with Priya")
        #expect(store.retryable == nil)
    }

    /// No new answer, no loss: the daily limit, no signal and Stop each leave the old reply and its card (from
    /// /code-review). Break: any of them taking the card, or your message, out of the chat.
    @Test(arguments: ["limit", "offline", "stop"]) func retryWithNoAnswerKeepsTheOldOne(_ how: String) async throws {
        let none: FakeServer.Answer =
            switch how {
            case "limit": .json(.ok, #"{"outcome":"daily_limit"}"#)
            case "offline": .offline
            default: Self.talk("How about Friday?")
            }
        let (store, _) = store([Self.talk("Sounds fun.", cards: Self.dinner), none])
        await store.send("Dinner with Priya")
        let before = store.items
        let asking = Task { await store.retry() }
        if how == "stop" {
            while !store.cooking { await Task.yield() }
            #expect(store.retrying == before.last?.actionId, "Out of sight while Nudge answers")
            store.stop()
        }
        await asking.value
        #expect(Array(store.items.prefix(before.count)) == before)
        #expect(store.retrying == nil)
        #expect(store.draft.isEmpty)
    }

    /// No Retry while a card is being saved: the new answer would offer it again (from /code-review). Break: Retry
    /// still there, so the promise could be made twice.
    @Test func noRetryWhileACardIsSaving() async throws {
        let held = FakeServer.Held(.json(.created, Self.bubble))
        let (store, _) = store([Self.talk("Sounds fun.", cards: Self.dinner), .held(held), .json(.noContent, "{}")])
        await store.send("Dinner with Priya")
        let card = try #require(store.items.last)
        let saving = Task { await store.save(card.id, savedWords: "Promised · Dinner with Priya") }
        await held.sent()
        #expect(store.retryable == nil)
        held.release()
        await saving.value
        #expect(store.retryable == nil)
    }

    /// A Retry that failed offers Try again only while the old answer could still be replaced: once its card is saved, or
    /// saving, a new answer would offer the promise again and drop its "Promised" line. Break: Try again still there,
    /// or doing something.
    @Test func noTryAgainOnceTheOldAnswersCardIsSaved() async throws {
        let held = FakeServer.Held(.json(.created, Self.bubble))
        let (store, server) = store([
            Self.talk("Sounds fun.", cards: Self.dinner), .offline, .held(held), .json(.noContent, "{}"),
            Self.talk("How about Friday?", cards: Self.dinner),
        ])
        await store.send("Dinner with Priya")
        let card = try #require(store.items.last)
        await store.retry()
        #expect(store.canTryAgain)
        let saving = Task { await store.save(card.id, savedWords: "Promised · Dinner with Priya") }
        await held.sent()
        #expect(!store.canTryAgain)
        held.release()
        await saving.value
        #expect(!store.canTryAgain)
        await store.tryAgain()
        let asked = server.requests.filter { $0.path == "/v1/agent/messages" }.count
        #expect(asked == 2, "Not asked again")
        let cards = store.items.compactMap { if case .card(_, let saved) = $0.body { saved } else { nil } }
        #expect(cards == ["Promised · Dinner with Priya"])
    }

    /// Try again asks your message, though an idea was tapped since, and its answer comes under it. Break: the idea's
    /// line taken as the message, so it's marked answered or asked again by Retry.
    @Test func tryAgainAsksYourMessageAfterAnIdea() async throws {
        let ideas = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"2 ideas for Priya","answer":{"kind":"ideas","ideas":[
            {"text":"Call Priya","details":"","countsAs":"call","friendIds":["p1"]},
            {"text":"Bring Priya lunch","details":"","countsAs":"give","friendIds":["p1"]}]}}
            """)
        let (store, server) = store([ideas, .offline, Self.talk("Sounds fun.")])
        await store.send("Ideas for Priya")
        let list = try #require(store.items.last)
        await store.send("Should I bring wine?")
        store.pickIdea(0, in: list.id)
        await store.tryAgain()
        #expect(try sent(server, 2)["text"] as? String == "Should I bring wine?")
        let turns = try #require(try sent(server, 2)["turns"] as? [[String: Any]])
        #expect(turns.contains { $0["text"] as? String == "Call Priya" })
        let last = store.items.suffix(2)
        #expect(last.first?.body == .you(text: "Should I bring wine?", answered: true, change: nil))
        #expect(last.last?.isReply == true)
    }

    /// Stop never hides help: a crisis answer that comes after it still shows the screen, and the words go (from
    /// /code-review). Break: nothing shown, or the words kept.
    @Test func helpShowsEvenAfterStop() async {
        let (store, _) = store([.json(.ok, #"{"outcome":"crisis"}"#)])
        let asking = Task { await store.send("I don't want to be here anymore") }
        while !store.cooking { await Task.yield() }
        store.stop()
        await asking.value
        #expect(store.crisisShown)
        #expect(store.items.isEmpty)
    }

    /// Nor do Clear chat, Stop then Clear chat, or a new Nudge day before the answer (spec 010, decision 5). Break: the
    /// answer dropped with the chat, so help never shows.
    @Test(arguments: ["clear", "stop, clear", "3 AM"]) func helpShowsThoughTheChatMovedOn(_ how: String) async {
        let held = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        var now = Date.now
        let (store, _) = store([.held(held)], now: { now })
        let asking = Task { await store.send("I don't want to be here anymore") }
        await held.sent()
        if how == "stop, clear" { store.stop() }
        if how == "3 AM" {
            now = now.addingTimeInterval(24 * 3600)
            _ = store.reopens()
        } else {
            store.clear()
        }
        held.release()
        await asking.value
        #expect(store.crisisShown)
        #expect(store.items.isEmpty)
    }

    /// Signed out before the answer: nothing shows to whoever has the phone next. Break: the help screen over the
    /// sign-in page, or the next account's Today.
    @Test func nothingShowsAfterSigningOut() async {
        let held = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        let (store, _) = store([.held(held)])
        let asking = Task { await store.send("I don't want to be here anymore") }
        await held.sent()
        store.forget()
        held.release()
        await asking.value
        #expect(!store.crisisShown)
    }

    /// Stop, then the app closed before the answer: the next open asks for that message's answer again (same action id,
    /// so the server gives the one it had), and help shows and the words go. Asked once only. Any other answer shows
    /// nothing. Break: no help, the words left on the phone, or an answer you stopped showing up.
    @Test(arguments: [true, false]) func helpShowsAfterStopAndClosingTheApp(_ crisis: Bool) async throws {
        let held = FakeServer.Held(.offline)
        let (first, before) = store([.held(held)])
        let asking = Task { await first.send("I don't want to be here anymore") }
        await held.sent()
        first.stop()

        let answer = crisis ? FakeServer.Answer.json(.ok, #"{"outcome":"crisis"}"#) : Self.talk("Sounds fun.")
        let (second, server) = store([.offline, answer])
        await second.checkForHelp()
        #expect(!second.crisisShown, "No signal: asked again the next time")
        await second.checkForHelp()
        #expect(second.crisisShown == crisis)
        #expect(second.items.isEmpty == crisis)
        #expect(!second.items.contains { $0.isReply })
        #expect(try sent(server, 1)["actionId"] as? String == sent(before, 0)["actionId"] as? String)
        await second.checkForHelp()
        #expect(server.requests.count == 2)
        let (third, _) = store([])
        #expect(third.items == second.items)
        held.release()
        await asking.value
    }

    /// The app closed while Nudge answered, with no Stop: the same day, your words are there with Try again; the next day
    /// without it. Help shows either way. Break: the words and the help both lost.
    @Test(arguments: [false, true]) func helpShowsAfterClosingWhileNudgeAnswered(_ nextDay: Bool) async {
        let held = FakeServer.Held(.offline)
        let (first, _) = store([.held(held)])
        let asking = Task { await first.send("I don't want to be here anymore") }
        await held.sent()
        let later = Date.now.addingTimeInterval(nextDay ? 24 * 3600 : 0)
        let (second, _) = store([.json(.ok, #"{"outcome":"crisis"}"#)], now: { later })
        #expect(second.items.contains { $0.isYourLine })
        #expect(second.canTryAgain == !nextDay)
        await second.checkForHelp()
        #expect(second.crisisShown)
        #expect(second.items.isEmpty)
        held.release()
        await asking.value
    }

    /// "Couldn't reach Nudge", then another message: the first is still watched, though the server said no to the first
    /// check (a sign-in it wouldn't take). Break: its help never shown.
    @Test func helpShowsForAMessageYouMovedOnFrom() async {
        let (store, _) = store([
            .offline, Self.talk("Sounds fun."), .json(.unauthorized, "{}"), .json(.ok, #"{"outcome":"crisis"}"#),
        ])
        await store.send("I don't want to be here anymore")
        await store.send("Dinner with Priya")
        await store.checkForHelp()
        #expect(!store.crisisShown)
        await store.checkForHelp()
        #expect(store.crisisShown)
        let mine = store.items.filter(\.isYourLine).map(\.body)
        #expect(mine == [.you(text: "Dinner with Priya", answered: true, change: nil)])
        #expect(store.items.contains { $0.isReply }, "The other message keeps its answer")
    }

    /// Retry, Stop, Retry: help for the first Retry takes your words and every answer they had. Break: the second
    /// Retry's reply left in the chat.
    @Test func helpTakesEveryAnswerTheWordsHad() async {
        let held = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        let (store, _) = store([Self.talk("Sounds fun."), .held(held), Self.talk("How about Friday?")])
        await store.send("I'm tired")
        let retrying = Task { await store.retry() }
        await held.sent()
        store.stop()
        await store.retry()
        held.release()
        await retrying.value
        #expect(store.crisisShown)
        #expect(store.items.isEmpty)
    }

    /// After Clear chat, a message still waited on is watched for help only while the app runs: its words are never kept
    /// on the phone. Break: cleared words written back.
    @Test func clearedWordsAreNeverKeptToAskAgain() async {
        let held = FakeServer.Held(.offline)
        let (first, _) = store([.held(held)])
        let asking = Task { await first.send("Something private") }
        await held.sent()
        first.clear()
        first.say("Hi")
        first.keep()
        let (second, server) = store([])
        await second.checkForHelp()
        #expect(server.requests.isEmpty)
        held.release()
        await asking.value
    }

    /// What Nudge looked at is kept with its reply. Break: the lines lost, or put on your message.
    @Test func lookedIsKeptWithTheReply() async throws {
        let looked = #"[{"text":"Looked at your notes about Priya","details":[],"friendId":"p1"}]"#
        let (store, _) = store([Self.talk("She's vegetarian.", looked: looked)])
        await store.send("What should I cook for Priya")
        #expect(
            try reply(store).looked == [.init(text: "Looked at your notes about Priya", details: [], friendId: "p1")])
    }

    private func turn(_ store: ChatStore) throws -> String? {
        guard case .nudge(_, _, let turn) = try reply(store).body else { return nil }
        return turn
    }

    /// One sleep of the typing at a time, waiting for each to start: a busy Mac starts it late (seen on 2026-12-22).
    private func advance(_ duration: Duration, by step: Duration, _ store: ChatStore) async {
        var left = duration
        while left > .zero, store.typing != nil {
            await clock.waitForSleepers()
            let shown = store.typing?.shown
            clock.advance(by: step)
            left -= step
            for _ in 0..<5000 where store.typing?.shown == shown { try? await Task.sleep(for: .milliseconds(1)) }
        }
    }
}

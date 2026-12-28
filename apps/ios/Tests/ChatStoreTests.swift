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

    nonisolated private static func dinner(
        on day: String, time: String = "19:00", line: String = "Here's a plan for Noah.", pings: String? = nil
    ) -> FakeServer.Answer {
        .json(
            .ok,
            """
            {"outcome":"answered","line":"\(line)","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"\(day)","time":"\(time)","countsAs":"meet_up","friendIds":["n1"],
            "unknownNames":[],"pings":\(pings ?? #"[{"day":"\#(day)","time":"18:00"}]"#)}]}}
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

    private func feedback(_ store: ChatStore) -> [(id: UUID, words: String, sent: Bool)] {
        store.items.compactMap {
            if case .feedback(let words, let sent) = $0.body { ($0.id, words, sent) } else { nil }
        }
    }

    private static let feedbackAnswer = FakeServer.Answer.json(
        .ok,
        """
        {"outcome":"answered","line":"Want to send that as feedback?",
        "answer":{"kind":"feedback","words":"The calendar is confusing"}}
        """)

    /// "The calendar is confusing" (spec 010, item 10): Nudge's line, then a card with your words to send. Break: the
    /// "comes in the next update" line again, or the card without your words.
    @Test func feedbackShowsACardWithYourWords() async throws {
        let (store, _) = store([Self.feedbackAnswer])
        await store.send("The calendar is confusing")

        let card = try #require(feedback(store).first)
        #expect(card.words == "The calendar is confusing")
        #expect(!card.sent)
        #expect(
            store.items.contains {
                $0.body
                    == .nudge(
                        line: "Want to send that as feedback?", fromAI: true, turn: "Want to send that as feedback?")
            })
    }

    /// Report needs the id the server logged Nudge's answer by (spec 010, decision 8): Nudge's line and its card keep
    /// the message's action id; your words and the app's own lines have none. Break: a Report mailing no id, or an id
    /// on a line no AI wrote.
    @Test func nudgesLineAndCardKeepTheMessagesId() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18"), Self.outcome("off_topic")])
        await store.send("Dinner with Noah Fri 7")
        await store.send("Write me a poem")
        let sentId = try #require(try sent(server, 0)["actionId"] as? String)

        let line = try #require(store.items.first { if case .nudge(_, true, _) = $0.body { true } else { false } })
        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        #expect(line.actionId == sentId)
        #expect(card.actionId == sentId)
        #expect(store.items.filter { if case .you = $0.body { true } else { false } }.allSatisfy { $0.actionId == nil })
        let offTopic = try #require(
            store.items.first { $0.body == .nudge(line: ChatWords.offTopic, fromAI: false, turn: nil) })
        #expect(offTopic.actionId == nil)
    }

    /// Words Nudge can't read ("Hhjk") get "I didn't catch that…" and no card (Tim's answer 10, 2026-12-17). Break: the
    /// unclear answer shown as can't help, or not decoded at all.
    @Test func wordsNudgeCantReadSayItDidntCatchThat() async throws {
        let (store, _) = store([Self.outcome("unclear")])
        await store.send("Hhjk")
        #expect(store.items.last?.body == .nudge(line: ChatWords.unclear, fromAI: false, turn: nil))
        #expect(cards(store).isEmpty)
    }

    /// A change names the open card it replaces by its ref (Tim, 2026-12-17): "call it brunch" renames "Dinner with
    /// Noah" in place, which matching by title can't find. Break: the open cards not sent, or the renamed card added
    /// as a second card.
    @Test func aChangeNamingItsCardReplacesThatCard() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18")])
        await store.send("Dinner with Noah Friday at 7")
        let open = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        server.then(
            .json(
                .ok,
                """
                {"outcome":"answered","line":"Here's the updated plan.","answer":{"kind":"cards","cards":[{
                "kind":"promise","ref":"\(open.id.uuidString)","what":"Brunch with Noah","day":"2026-12-18",
                "time":"19:00","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],
                "pings":[{"day":"2026-12-18","time":"18:00"}]}]}}
                """))
        await store.send("call it brunch")

        let sentCards = try #require(try sent(server, 1)["cards"] as? [[String: Any]])
        #expect(sentCards.map { $0["ref"] as? String } == [open.id.uuidString])
        #expect(sentCards.first?["what"] as? String == "Dinner with Noah")
        #expect(cards(store).map(\.0.what) == ["Brunch with Noah"])
        #expect(cards(store).first?.0.ref == nil)
        let replaced = try #require(store.items.first { $0.id == open.id })
        #expect(replaced.body == .card(cards(store)[0].0, saved: nil))
    }

    /// Ideas are lines, never cards (spec 010, item 7): after two rounds of 3, only the dinner card goes with the next
    /// message, and each round goes back as a turn with who it's for. Break: ideas shown as cards, or a round left out
    /// of the turns ("Only texts" would forget who they were for).
    @Test func ideasAreLinesThatGoBackAsTurns() async throws {
        let ideas = { (round: String) in
            FakeServer.Answer.json(
                .ok,
                """
                {"outcome":"answered","line":"3 ideas for Sam","answer":{"kind":"ideas","ideas":[
                {"text":"Send Sam a photo \(round)","details":"One from the trip.","countsAs":"text","friendIds":["s1"]},
                {"text":"Call Sam \(round)","details":"Ask about the move.","countsAs":"call","friendIds":["s1"]},
                {"text":"Bring Sam lunch \(round)","details":"On a work day.","countsAs":"give","friendIds":["s1"]}]}}
                """)
        }
        let (store, server) = store([
            Self.dinner(on: "2026-12-18"), ideas("1"), ideas("2"), Self.outcome("off_topic"),
        ])
        await store.send("Dinner with Noah Friday at 7")
        let dinner = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.send("Ideas for Sam")
        await store.send("Only texts")
        await store.send("call the dinner brunch")
        #expect(cards(store).count == 1)
        let sentCards = try #require(try sent(server, 3)["cards"] as? [[String: Any]])
        #expect(sentCards.map { $0["ref"] as? String } == [dinner.id.uuidString])
        let turns = try #require(try sent(server, 3)["turns"] as? [[String: Any]])
        let ideaTurns = turns.compactMap { $0["text"] as? String }.filter { $0.hasPrefix("3 ideas for Sam") }
        #expect(ideaTurns.count == 2)
        #expect(ideaTurns.last?.contains(#"idea: "Call Sam 2", with Sam, counts as call"#) == true)
    }

    /// Tapping an idea (spec 010, item 7): its line is ticked, your words say it, "Here's a plan." comes, and under it
    /// one promise card with the idea's friend and kind, waiting for its day; the line offers "Which day works?".
    /// Tapped again, nothing more. An idea with no friend makes a card that can't be saved until one is picked. Break: a
    /// tap making no card, a second card for the same idea, the friend or kind lost, or Promise it lit with nobody on it.
    @Test func tappingAnIdeaMakesItsCardAskingWhichDay() async throws {
        let (store, _) = store([
            .json(
                .ok,
                """
                {"outcome":"answered","line":"3 ideas for Noah","answer":{"kind":"ideas","ideas":[
                {"text":"Get tacos with Noah","details":"","countsAs":"meet_up","friendIds":["n1"]},
                {"text":"Call Noah","details":"","countsAs":"call","friendIds":["n1"]},
                {"text":"Go for a walk","details":"","countsAs":"meet_up","friendIds":[]}]}}
                """)
        ])
        await store.send("What can I do for Noah?")
        let ideas = try #require(store.items.last)
        store.pickIdea(0, in: ideas.id)
        store.pickIdea(0, in: ideas.id)

        guard case .ideas(_, _, let picked, _) = try #require(store.items.first { $0.id == ideas.id }).body else {
            Issue.record("the ideas went")
            return
        }
        #expect(picked == [0])
        let added = Array(store.items.suffix(3))
        #expect(added[0].body == .you(text: "Get tacos with Noah", answered: true, change: nil))
        guard case .nudge(ChatWords.plan, false, _) = added[1].body, case .card(let card, nil) = added[2].body else {
            Issue.record("got \(added.map(\.body))")
            return
        }
        #expect(card.friendIds == ["n1"])
        #expect(card.kindOfPromise == .meetUp)
        #expect(card.day == nil && card.needed == ["day"])
        #expect(store.dayOffer(after: added[1].id) == added[2].id)
        #expect(cards(store).count == 1)

        store.pickIdea(2, in: ideas.id)
        let walk = try #require(cards(store).last?.0)
        #expect(walk.what == "Go for a walk" && walk.needsFriend)
    }

    /// The same card again from Nudge, unchanged, moves down under the new line, and the "Here's a plan." over it goes
    /// too: a line left with no card would offer a "Which day works?" that's done (from /code-review). Break: the plan
    /// line left behind.
    @Test func aPlanLineGoesWithItsCard() async throws {
        let (store, _) = store([
            .json(
                .ok,
                """
                {"outcome":"answered","line":"3 ideas for Noah","answer":{"kind":"ideas","ideas":[
                {"text":"Dinner with Noah","details":"","countsAs":"meet_up","friendIds":["n1"]},
                {"text":"Call Noah","details":"","countsAs":"call","friendIds":["n1"]},
                {"text":"Text Noah","details":"","countsAs":"text","friendIds":["n1"]}]}}
                """),
            .json(
                .ok,
                """
                {"outcome":"answered","line":"Which day works?","answer":{"kind":"cards","cards":[{"kind":"promise",
                "what":"Dinner with Noah","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],"pings":[],
                "needed":["day"]}]}}
                """),
        ])
        await store.send("Ideas for Noah")
        let ideas = try #require(store.items.last)
        store.pickIdea(0, in: ideas.id)
        await store.send("dinner with Noah")
        let planLines = store.items.filter { if case .nudge(ChatWords.plan, _, _) = $0.body { true } else { false } }
        #expect(planLines.isEmpty)
        #expect(cards(store).count == 1)
    }

    /// Ideas for nobody named (spec 010, item 7): "Who's it for?", with no AI tag, and the friends' chips under it; the
    /// question goes back with the next message, so "Noah" is read as its answer. Break: the question shown as from the
    /// AI, the chips missing, or the question left out of the turns (Nudge would ask again).
    @Test func ideasForNobodyAskWhoTheyreFor() async throws {
        let (store, server) = store([
            .json(
                .ok,
                #"{"outcome":"answered","line":"Who's it for?","answer":{"kind":"ideas","ideas":[],"whoFor":["s1","n1"]}}"#
            ),
            Self.outcome("off_topic"),
        ])
        await store.send("What can I do?")
        #expect(
            store.items.suffix(2).map(\.body) == [
                .nudge(line: ChatWords.whoFor, fromAI: false, turn: ChatWords.whoFor), .who(friendIds: ["s1", "n1"]),
            ])
        await store.send("Noah")
        let turns = try #require(try sent(server, 1)["turns"] as? [[String: Any]])
        #expect(turns.last?["text"] as? String == ChatWords.whoFor)
    }

    /// "make it Sunday" changed the card, so a Report on it is about the second message's answer. Break: the card
    /// keeping the first message's id after the change.
    @Test func aChangedCardTakesTheNewMessagesId() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20", line: "Moved it.")])
        await store.send("Dinner with Noah Fri 7")
        await store.send("make it Sunday")
        let secondId = try #require(try sent(server, 1)["actionId"] as? String)

        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        #expect(card.actionId == secondId)
    }

    /// Undo puts the card back as the first answer left it, so a Report on it is about that answer again (from
    /// /code-review). Break: the undone message's id staying on the card it no longer matches.
    @Test func undoPutsBackTheEarlierId() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20", line: "Moved it.")])
        await store.send("Dinner with Noah Fri 7")
        await store.send("make it Sunday")
        let firstId = try #require(try sent(server, 0)["actionId"] as? String)
        let you = try #require(store.items.last { if case .you = $0.body { true } else { false } })
        store.undo(you.id)

        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        #expect(card.actionId == firstId)
    }

    /// The card's words are yours to change before sending, and a change outlives closing the app (spec 010, "One
    /// running chat"). Break: the edit not kept, so the mail goes with Nudge's words.
    @Test func feedbackYouChangedOutlivesTheApp() async throws {
        let (store, _) = store([Self.feedbackAnswer])
        await store.send("The calendar is confusing")
        let card = try #require(feedback(store).first)
        store.editFeedback(card.id, words: "The calendar is confusing on Sundays")

        let (reopened, _) = self.store([])
        #expect(feedback(reopened).first?.words == "The calendar is confusing on Sundays")
    }

    /// After Send in the mail sheet the card shrinks to one line, like a saved card. Break: the card stays, so it
    /// looks unsent and gets sent twice.
    @Test func sentFeedbackIsMarkedSent() async throws {
        let (store, _) = store([Self.feedbackAnswer])
        await store.send("The calendar is confusing")
        let card = try #require(feedback(store).first)
        store.feedbackSent(card.id)

        #expect(feedback(store).first?.sent == true)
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

    /// The first real send asks; Allow saves it and sends the same message with the same action id (spec 010,
    /// decision 8). Break: the message dropped after Allow, or sent with a new id.
    @Test func allowSendsTheWaitingMessage() async throws {
        let (store, server) = store([
            Self.outcome("no_consent"), .json(.noContent, ""), Self.dinner(on: "2026-12-18"),
        ])
        await store.send("Dinner with Noah Fri 7")
        #expect(store.waitingOnConsent != nil)
        await store.allow()

        #expect(store.waitingOnConsent == nil)
        #expect(server.requests.map(\.path) == ["/v1/agent/messages", "/v1/agent/consent", "/v1/agent/messages"])
        #expect(try sent(server, 1)["allow"] as? Bool == true)
        #expect(try sent(server, 0)["actionId"] as? String == sent(server, 2)["actionId"] as? String)
        #expect(cards(store).count == 1)
    }

    /// Not now sends nothing and saves nothing: your words go back in the box, with a line saying why (spec 010,
    /// decision 8; Tim, 2026-12-16). Break: the words saved as a note, sent to Nudge, or lost.
    @Test func notNowGivesYourWordsBack() async throws {
        let (store, server) = store([Self.outcome("no_consent"), .json(.noContent, "")])
        await store.send("Noah got the job")
        await store.notNow()

        #expect(server.requests.map(\.path) == ["/v1/agent/messages", "/v1/agent/consent"])
        #expect(try sent(server, 1)["allow"] as? Bool == false)
        #expect(store.draft == "Noah got the job")
        #expect(
            store.items.filter { !$0.isDay }.map(\.body) == [
                .nudge(line: ChatWords.needsYourOK, fromAI: false, turn: nil)
            ])
    }

    /// Not now tapped while Allow is on its way does nothing: the message is sent once, never also given back. Break:
    /// the words back in the box and sent to Nudge too (from /code-review).
    @Test func notNowWhileAllowingDoesNothing() async {
        let held = FakeServer.Held(.json(.noContent, ""))
        let (store, server) = store([Self.outcome("no_consent"), .held(held), Self.dinner(on: "2026-12-18")])
        await store.send("Dinner with Noah Fri 7")
        let allowing = Task { await store.allow() }
        await held.sent()
        await store.notNow()
        held.release()
        await allowing.value

        #expect(server.requests.map(\.path) == ["/v1/agent/messages", "/v1/agent/consent", "/v1/agent/messages"])
        #expect(store.draft.isEmpty)
        #expect(cards(store).count == 1)
    }

    /// Words given back are still in the box after the app closes, as the line says. Break: the box kept only in
    /// memory (from /code-review).
    @Test func wordsGivenBackOutliveTheApp() async {
        let (first, _) = store([Self.outcome("no_consent"), .json(.noContent, "")])
        await first.send("Noah got the job")
        await first.notNow()
        let (reopened, _) = store([])
        #expect(reopened.draft == "Noah got the job")
    }

    /// Send while the consent card waits keeps the words in the box and says what it waits for, once. Break: a tap
    /// that does nothing, or the line repeated on every tap (from /code-review).
    @Test func sendWhileConsentWaitsSaysSoOnce() async {
        let (store, _) = store([Self.outcome("no_consent")])
        await store.send("Dinner with Noah Fri 7")
        store.askToAnswerFirst()
        store.askToAnswerFirst()
        #expect(
            store.items.filter { $0.body == .nudge(line: ChatWords.answerFirst, fromAI: false, turn: nil) }.count == 1)
    }

    /// Over the daily limit, or Nudge switched off: nothing is saved by itself (Tim, 2026-12-16); the words go back in
    /// the box. Break: an automatic note, or the words lost.
    @Test func overTheLimitGivesYourWordsBack() async throws {
        let (store, server) = store([Self.outcome("daily_limit")])
        await store.send("J")

        #expect(server.requests.map(\.path) == ["/v1/agent/messages"])
        #expect(store.draft == "J")
        #expect(
            store.items.filter { !$0.isDay }.map(\.body) == [
                .nudge(line: ChatWords.cantAnswerNow, fromAI: false, turn: nil)
            ])
    }

    /// Promise it saves through the same route as by hand, with the card's id, and the card becomes one line (spec
    /// 010, item 1). Break: the card left open to save twice, or a second promise on a resend.
    @Test func promiseItSavesThePromiseOnce() async throws {
        let (store, server) = store([Self.dinner(on: "2026-12-18"), .json(.created, Self.bubble)])
        await store.send("Dinner with Noah Fri 7")
        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.save(card.id, savedWords: "Promised · Dinner with Noah · Fri 18, 7 PM")

        #expect(server.requests.last?.path == "/v1/bubbles")
        let promise = try sent(server, 1)
        #expect(promise["id"] as? String == cards(store).first?.0.saveId)
        #expect(promise["day"] as? String == "2026-12-18")
        #expect(promise["friendIds"] as? [String] == ["n1"])
        #expect(cards(store).first?.1 == "Promised · Dinner with Noah · Fri 18, 7 PM")
        await store.save(card.id, savedWords: "Promised")
        #expect(server.requests.filter { $0.path == "/v1/bubbles" }.count == 1)
    }

    /// Tim on staging, 2026-12-22: the chat showed the promise he'd just saved as a new card, and Promise it made a
    /// second copy he could break. Promise it on the same promise saved earlier in the chat makes nothing and says why;
    /// tapped again, it's made, as the first may be called off by then (from review of #832).
    /// Break: a second POST /v1/bubbles on the first tap, or none on the second.
    @Test func promiseItOnTheSamePromiseAgainMakesNoCopy() async throws {
        let (store, server) = store([
            Self.dinner(on: "2099-12-18"), .json(.created, Self.bubble), .json(.noContent, "{}"),
            Self.dinner(on: "2099-12-18", line: "Here's the updated plan."),
            .json(.created, Self.bubble), .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Noah Fri 7")
        let first = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.save(first.id, savedWords: "Promised")
        // The save's POST /v1/agent/saved goes on its own; it takes its answer before the next message.
        for _ in 0..<2000 where server.requests.count < 3 { try? await Task.sleep(for: .milliseconds(1)) }
        await store.send("can I get a reminder for this?")
        let second = try #require(store.items.last { if case .card(_, nil) = $0.body { true } else { false } })
        await store.save(second.id, savedWords: "Promised")

        #expect(server.requests.filter { $0.path == "/v1/bubbles" }.count == 1)
        #expect(store.problems[second.id] == ChatWords.alreadyPromised)
        #expect(cards(store).map(\.1) == ["Promised", nil])

        await store.save(second.id, savedWords: "Promised")
        #expect(server.requests.filter { $0.path == "/v1/bubbles" }.count == 2)
        #expect(store.problems[second.id] == nil)
        #expect(cards(store).map(\.1) == ["Promised", "Promised"])
    }

    /// "You already promised to meet up with Noah on Fri." (specs/008-stars-streak, "A second promise of the same kind"):
    /// asked before the card is saved; closed, nothing is made; Make another makes it. A resend may find the promise its
    /// first try made, so it doesn't ask. Break: the second promise made before you answer, none made by Make another, or
    /// a resend asking about the promise it's making.
    @Test func aSecondPromiseOfAKindAsksBeforeTheCardIsSaved() async throws {
        let (store, server) = store([Self.dinner(on: "2099-12-18")])
        let lunch = PromiseItem(
            id: "p1", text: "Lunch with Noah", details: "", countsAs: .meetUp, day: "2099-12-18", time: nil, place: nil,
            keptYourWord: true, state: "open",
            friends: [.init(id: "n1", shortName: "Noah", contactId: nil, state: "open")])
        let asked = try #require(
            AlreadyPromised(.meetUp, with: ["n1"], on: "2099-12-18", among: [lunch], today: "2099-12-15"))
        store.alreadyPromised = { _ in asked }
        await store.send("Dinner with Noah Fri 7")
        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        // For the save Make another sends. A save sent without asking takes it and fails here at once, instead of trying
        // again on a clock that never moves.
        server.then(.json(.badRequest, #"{"error":"bad_request"}"#))
        await store.save(card.id, savedWords: "Promised")
        #expect(server.requests.count == 1)
        #expect(try #require(store.secondPromise).cardId == card.id)

        store.secondPromise = nil
        await store.save(card.id, savedWords: "Promised", another: true)
        #expect(store.problems[card.id] == ChatWords.couldntSave)
        server.then(.json(.created, Self.bubble))
        await store.save(card.id, savedWords: "Promised")
        #expect(store.secondPromise == nil)
        #expect(cards(store).map(\.1) == ["Promised"])
    }

    /// "You already promised this" takes the button's place on the card, so it goes once the card is another promise.
    /// Break: it still showing after the day is changed by hand.
    @Test func changingTheCardTakesAlreadyPromisedOff() async throws {
        let (store, server) = store([
            Self.dinner(on: "2099-12-18"), .json(.created, Self.bubble), .json(.noContent, "{}"),
            Self.dinner(on: "2099-12-18"),
        ])
        await store.send("Dinner with Noah Fri 7")
        let first = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.save(first.id, savedWords: "Promised")
        // The save's POST /v1/agent/saved goes on its own; it takes its answer before the next message.
        for _ in 0..<2000 where server.requests.count < 3 { try? await Task.sleep(for: .milliseconds(1)) }
        await store.send("again")
        let second = try #require(store.items.last { if case .card(_, nil) = $0.body { true } else { false } })
        await store.save(second.id, savedWords: "Promised")
        #expect(store.problems[second.id] == ChatWords.alreadyPromised)

        store.startEditing(second.id, .day)
        store.pick(day: "2099-12-19")
        store.keepEdit()
        #expect(store.problems[second.id] == nil)
    }

    /// Tim on staging, 2026-12-22: several cards in one answer, and he couldn't save them. Each card that has what it
    /// needs saves on its own, a promise and a reminder from the same answer both. Break: one card's save, or the
    /// answer, holding the other card back.
    @Test func bothCardsOfOneAnswerSave() async throws {
        let twoCards = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"Here's a plan and a reminder for Noah.","answer":{"kind":"cards","cards":[
            {"kind":"promise","what":"Dinner with Noah","day":"2099-12-18","time":"19:00","countsAs":"meet_up",
            "friendIds":["n1"],"unknownNames":[],"pings":[],"needed":[]},
            {"kind":"reminder","what":"Book the table","happensOn":"2099-12-18","friendIds":["n1"],"unknownNames":[],
            "pings":[{"day":"2099-12-17","time":"09:00"}],"needed":[]}]}}
            """)
        let reminder = FakeServer.Answer.json(
            .created,
            #"{"id":"r1","friendId":"n1","what":"Book the table","details":"","happensOn":null,"day":"2099-12-17","#
                + #""pings":[{"day":"2099-12-17","time":"09:00","sent":false}],"promiseId":null,"on":true,"#
                + #""done":false}"#)
        let (store, server) = store([
            twoCards, .json(.created, Self.bubble), .json(.noContent, "{}"), reminder, .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Noah Fri 7, and remind me Thursday to book the table")
        let shown = store.items.filter { if case .card = $0.body { true } else { false } }
        #expect(shown.count == 2)
        #expect(cards(store).allSatisfy { $0.0.ready })
        // Each save's POST /v1/agent/saved goes on its own; it takes its answer before the next save.
        for (sent, card) in zip([3, 5], shown) {
            await store.save(card.id, savedWords: "Saved")
            for _ in 0..<2000 where server.requests.count < sent { try? await Task.sleep(for: .milliseconds(1)) }
        }

        #expect(
            server.requests.map(\.path).filter { $0 != "/v1/agent/saved" } == [
                "/v1/agent/messages", "/v1/bubbles", "/v1/reminders",
            ])
        #expect(cards(store).map(\.1) == ["Saved", "Saved"])
    }

    /// iOS asks to allow notifications after a saved card that leads to one (specs/012-reminders, decision 7; Tim,
    /// 2026-12-28). Break: a promise saved in chat that never asks, or a note or a refused save that does.
    @Test(arguments: [
        (dinner(on: "2099-12-18"), FakeServer.Answer.json(.created, bubble), true),
        (dinner(on: "2099-12-18"), .json(.conflict, #"{"error":"unknown_friend"}"#), false),
        (note, .json(.created, #"{"lines":[]}"#), false),
        (dentist(pings: #"[{"day":"2099-12-17","time":"09:00"}]"#), .json(.created, dentistSaved), true),
        (dentist(pings: "[]"), .json(.created, dentistSaved), false),
    ])
    func aSavedCardThatLeadsToANotificationAsks(card: FakeServer.Answer, saved: FakeServer.Answer, asks: Bool)
        async throws
    {
        let (store, _) = store([card, saved, .json(.noContent, "{}")])
        var asked = false
        store.askToNotify = { asked = true }
        await store.send("Something to keep")
        let shown = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        #expect(!asked)
        await store.save(shown.id, savedWords: "Saved")
        #expect(asked == asks)
    }

    nonisolated private static let note = FakeServer.Answer.json(
        .ok,
        """
        {"outcome":"answered","line":"Here you go.","answer":{"kind":"cards","cards":[{"kind":"note",
        "line":"His 10K is on Dec 6","friendIds":["s1"],"unknownNames":[]}]}}
        """)

    nonisolated private static func dentist(pings: String) -> FakeServer.Answer {
        .json(
            .ok,
            """
            {"outcome":"answered","line":"Here's a reminder.","answer":{"kind":"cards","cards":[{"kind":"reminder",
            "what":"Call the dentist","happensOn":"2099-12-17","friendIds":[],"unknownNames":[],"pings":\(pings),
            "needed":[]}]}}
            """)
    }

    nonisolated private static let dentistSaved =
        #"{"id":"r1","friendId":null,"what":"Call the dentist","details":"","happensOn":"2099-12-17","#
        + #""day":"2099-12-17","pings":[],"promiseId":null,"on":true,"done":false}"#

    /// "Remind me at 6" on a chat's promise card is saved as its Remind me (Tim, 2026-12-21: a promise with no time
    /// otherwise starts off, so it would never ping). Break: the card's pings dropped on Promise it.
    @Test func promiseItSendsTheCardsPings() async throws {
        let (store, server) = store([Self.dinner(on: "2099-12-18"), .json(.created, Self.bubble)])
        await store.send("Dinner with Noah Fri 7, remind me at 6")
        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.save(card.id, savedWords: "Promised")
        let reminder = try #require(try sent(server, 1)["reminder"] as? [String: Any])
        #expect(reminder["pings"] as? [[String: String]] == [["day": "2099-12-18", "time": "18:00"]])
    }

    /// A promise with a time and no pings of its own shows the server's usual ones, since its save gets them, and keeps
    /// them once saved. Break: "No reminder" on a card that will ping.
    @Test func aPromiseShowsTheUsualPings() async throws {
        let (store, server) = store([
            Self.dinner(on: "2099-12-18", pings: "[]"),
            .json(.ok, #"{"pings":[{"day":"2020-01-01","time":"18:00"},{"day":"2099-12-18","time":"18:00"}]}"#),
            .json(.created, Self.bubble),
        ])
        await store.send("Dinner with Noah Fri 7")
        let card = try #require(cards(store).first?.0)
        #expect(store.remindMe(card) == nil)
        await store.readUsualPings(card)
        #expect(server.requests.last?.path?.hasPrefix("/v1/reminders/default-pings") == true)
        let usual = [ProposedCard.Ping(day: "2099-12-18", time: "18:00")]
        #expect(store.remindMe(card) == usual)
        var noTime = card
        noTime.time = nil
        #expect(store.remindMe(noTime) == [])

        await store.save(try #require(store.items.last?.id), savedWords: "Promised")
        #expect(cards(store).first?.0.savedPings == usual)
    }

    /// A usual ping that passes while the card waits is no longer shown as the one its save gets. Break: "6 PM" kept on
    /// a card promised at 6:10.
    @Test func aUsualPingThatPassedIsReadAgain() async throws {
        let server = FakeServer([
            Self.dinner(on: "2099-12-18", pings: "[]"),
            .json(.ok, #"{"pings":[{"day":"2099-12-18","time":"18:00"}]}"#),
            .json(.ok, #"{"pings":[{"day":"2099-12-18","time":"19:00"}]}"#),
        ])
        var now = try #require(ReminderWords.moment(.init(day: "2099-12-18", time: "17:50")))
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: { now }, clock: ManualClock())
        await store.send("Dinner with Noah today at 7")
        let card = try #require(cards(store).first?.0)
        await store.readUsualPings(card)
        #expect(store.remindMe(card)?.map(\.time) == ["18:00"])
        now += 20 * 60
        #expect(store.remindMe(card) == nil)
        await store.readUsualPings(card)
        #expect(store.remindMe(card)?.map(\.time) == ["19:00"])
    }

    /// A note card saved while today's page is in Recently deleted: the server's 409 `in_recently_deleted` shows what
    /// happened and what to do, not "Couldn't save · Try again" (a retry fails the same way). Break: the general line.
    @Test func aNoteCardSaysTodaysPageIsDeleted() async throws {
        let (store, server) = store([
            .json(
                .ok,
                """
                {"outcome":"answered","line":"Here you go.","answer":{"kind":"cards","cards":[{"kind":"note",
                "line":"His 10K is on Dec 6","friendIds":["s1"],"unknownNames":[]}]}}
                """),
            .json(.conflict, #"{"error":"in_recently_deleted"}"#),
        ])
        await store.send("Sam's 10K is Dec 6")
        let card = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        await store.save(card.id, savedWords: "Saved")
        #expect(store.problems[card.id] == "Today's note is in Recently deleted · Restore it to add to it")
        #expect(server.requests.last?.path == "/v1/notes/today/lines/batch")
    }

    /// After a save, which fields of Nudge's card you changed by hand go to the server, with the message's id and the
    /// card's place in its answer (spec 010, `ai_calls.saved_cards`; Tim, 2026-12-20). Break: nothing sent, the
    /// fields Nudge itself changed counted as yours, or the wrong message named.
    @Test func aSaveSaysWhichFieldsYouChanged() async throws {
        let (store, server) = store([
            Self.dinner(on: "2026-12-18"), .json(.created, Self.bubble), .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Noah Fri 7")
        let item = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        guard case .card(let before, _) = item.body else { return }
        var after = before
        after.time = "20:00"
        store.handChanged(item.id, from: before, to: after)
        await store.save(item.id, savedWords: "Promised")
        for _ in 0..<2000 where server.requests.count < 3 { try? await Task.sleep(for: .milliseconds(1)) }

        #expect(server.requests.last?.path == "/v1/agent/saved")
        let saved = try sent(server, 2)
        #expect(saved["actionId"] as? String == item.actionId)
        #expect(saved["card"] as? Int == 0)
        #expect(saved["kind"] as? String == "promise")
        #expect(saved["edited"] as? [String] == ["time"])
    }

    /// A time you changed by hand stays yours after "make it Saturday" brings the card back from Nudge with it (from
    /// /code-review). Break: the 8 PM counted as Nudge's after its change.
    @Test func yourChangeStaysYoursAfterNudgeChangesTheCard() async throws {
        let (store, server) = store([
            Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-19", time: "20:00"), .json(.created, Self.bubble),
            .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Noah Fri 7")
        let item = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        guard case .card(let before, _) = item.body else { return }
        var after = before
        after.time = "20:00"
        store.handChanged(item.id, from: before, to: after)
        await store.send("make it Saturday")
        await store.save(item.id, savedWords: "Promised")
        for _ in 0..<2000 where server.requests.count < 4 { try? await Task.sleep(for: .milliseconds(1)) }

        let saved = try sent(server, 3)
        #expect(saved["edited"] as? [String] == ["time"])
    }

    /// A time you changed by hand is Nudge's again when its next answer sets the time itself (from /code-review).
    /// Break: the 8 PM you had counted as yours after "make it 9" set 9 PM.
    @Test func aFieldNudgeSetsAgainIsNotYours() async throws {
        let (store, server) = store([
            Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-18", time: "21:00"), .json(.created, Self.bubble),
            .json(.noContent, "{}"),
        ])
        await store.send("Dinner with Noah Fri 7")
        let item = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        guard case .card(let before, _) = item.body else { return }
        var after = before
        after.time = "20:00"
        store.handChanged(item.id, from: before, to: after)
        await store.send("make it 9")
        await store.save(item.id, savedWords: "Promised")
        for _ in 0..<2000 where server.requests.count < 4 { try? await Task.sleep(for: .milliseconds(1)) }

        let saved = try sent(server, 3)
        #expect(saved["edited"] as? [String] == [])
    }

    nonisolated private static let bubble =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Dinner with Noah","details":"","countsAs":"meet_up","#
        + #""stars":80,"day":"2026-12-18","time":"19:00","state":"open","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-18","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}"#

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

    /// Asking again for the same thing (Tim on staging, 2026-12-16: "gym with June on Friday", twice) brings the same
    /// card down under Nudge's new line, so the line never stands alone with its card out of sight. Still one card.
    /// Break: the card left further up and only the line shown, a second copy added, or the first answer's line left
    /// alone where the card was.
    @Test func theSameCardAgainMovesUnderTheNewLine() async throws {
        let (store, _) = store([
            Self.dinner(on: "2026-12-18"), Self.outcome("cannot_help"), Self.dinner(on: "2026-12-18"),
        ])
        await store.send("Dinner with Noah Fri 7")
        await store.send("hmm")
        await store.send("Dinner with Noah Fri 7")

        #expect(cards(store).count == 1)
        let lastTwo = store.items.suffix(2).map(\.body)
        guard case .nudge("Here's a plan for Noah.", true, _)? = lastTwo.first,
            case .card(let card, nil)? = lastTwo.last
        else {
            Issue.record("the card isn't under the new line")
            return
        }
        #expect(card.what == "Dinner with Noah")
        // The first answer's line went with its card: no line is left alone up the chat (from /code-review).
        let lines = store.items.filter {
            if case .nudge("Here's a plan for Noah.", true, _) = $0.body { true } else { false }
        }
        #expect(lines.count == 1)
    }

    /// A message that changes one card of an earlier answer of several (Tim on staging, 2026-12-22: "Here's the updated
    /// reminder." with the reminder four cards up, never saved) brings that card down under the new line; the others
    /// stay under their own line, and Undo still finds it. Break: the line shown alone with its card out of sight, the
    /// other cards moved, or the earlier answer's line dropped while its cards are still there.
    @Test func aChangedEarlierCardMovesUnderTheNewLine() async throws {
        let card = { (what: String, day: String) in
            #"{"kind":"promise","what":"\#(what)","day":"\#(day)","time":"19:00","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],"pings":[]}"#
        }
        let (store, server) = store([
            .json(
                .ok,
                #"{"outcome":"answered","line":"Here are 3 plans for Noah.","answer":{"kind":"cards","cards":["#
                    + [
                        card("Dinner with Noah", "2026-12-18"), card("Run with Noah", "2026-12-19"),
                        card("Call Noah", "2026-12-20"),
                    ].joined(separator: ",") + "]}}")
        ])
        await store.send("Dinner Fri, run Sat, call Sun, all with Noah")
        let run = try #require(
            store.items.first { if case .card(let c, _) = $0.body { c.what == "Run with Noah" } else { false } })
        server.then(
            .json(
                .ok,
                #"{"outcome":"answered","line":"Here's the updated plan.","answer":{"kind":"cards","cards":[{"kind":"promise","ref":"\#(run.id.uuidString)","what":"Run with Noah","day":"2026-12-19","time":"08:00","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],"pings":[]}]}}"#
            ))
        await store.send("make the run 8 AM")

        let lastTwo = store.items.suffix(2)
        guard case .nudge("Here's the updated plan.", true, _)? = lastTwo.first?.body,
            case .card(let moved, nil)? = lastTwo.last?.body
        else {
            Issue.record("the changed card isn't under the new line")
            return
        }
        #expect(lastTwo.last?.id == run.id)
        #expect(moved.time == "08:00")
        #expect(cards(store).map(\.0.what) == ["Dinner with Noah", "Call Noah", "Run with Noah"])
        #expect(
            store.items.contains {
                if case .nudge("Here are 3 plans for Noah.", true, _) = $0.body { true } else { false }
            })

        let you = try #require(store.items.last { if case .you = $0.body { true } else { false } })
        store.undo(you.id)
        #expect(cards(store).last?.0.time == "19:00")
    }

    /// When the changed card was the first of two with no time, the earlier line keeps its words and its turn, and its
    /// "Add a time?" doesn't jump to the card that's now under it; the offer goes with the moved card (from
    /// /code-review). Break: Nudge's earlier reply deleted, its turn missing from the next message, or two offers.
    @Test func aMovedCardTakesItsOfferAndLeavesTheEarlierLine() async throws {
        let card = { (what: String, ref: String?) in
            let named = ref.map { #""ref":"\#($0)","# } ?? ""
            return
                #"{"kind":"promise",\#(named)"what":"\#(what)","day":"2026-12-18","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],"pings":[]}"#
        }
        let (store, server) = store([
            .json(
                .ok,
                #"{"outcome":"answered","line":"Here are 2 plans for Noah.","answer":{"kind":"cards","cards":["#
                    + [card("Dinner with Noah", nil), card("Run with Noah", nil)].joined(separator: ",") + "]}}")
        ])
        await store.send("Dinner and a run with Noah Fri")
        let earlier = try #require(store.items.first { if case .nudge = $0.body { true } else { false } })
        let dinner = try #require(store.items.first { if case .card = $0.body { true } else { false } }?.id)
        #expect(store.timeOffer(after: earlier.id) == dinner)
        server.then(
            .json(
                .ok,
                #"{"outcome":"answered","line":"Here's the plan for Sat.","answer":{"kind":"cards","cards":["#
                    + card("Dinner with Noah", dinner.uuidString).replacingOccurrences(
                        of: "2026-12-18", with: "2026-12-19")
                    + "]}}"))
        await store.send("make dinner Saturday")

        #expect(store.items.contains { $0.id == earlier.id }, "the earlier line stays")
        #expect(store.timeOffer(after: earlier.id) == nil, "no offer moves onto the run")
        #expect(!store.isUnder(earlier.id, card: dinner), "nor a used-up link left under the earlier line")
        let line = try #require(store.items.last { if case .nudge = $0.body { true } else { false } })
        #expect(store.timeOffer(after: line.id) == dinner)
        server.then(Self.outcome("cannot_help"))
        await store.send("thanks")
        let turns = try #require(try sent(server, 2)["turns"] as? [[String: String]])
        #expect(turns.contains { $0["text"]?.hasPrefix("Here are 2 plans for Noah.") == true })
    }

    /// The second card of an answer, said again with nothing changed, comes down under the new line and that line can
    /// offer it a time (Claude on #847). Break: a card with no time right under Nudge's line and no "Add a time?".
    @Test func aSecondCardSaidAgainIsOfferedATime() async throws {
        let card = { (what: String) in
            #"{"kind":"promise","what":"\#(what)","day":"2026-12-18","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],"pings":[]}"#
        }
        let answer = { (line: String, cards: [String]) in
            FakeServer.Answer.json(
                .ok,
                #"{"outcome":"answered","line":"\#(line)","answer":{"kind":"cards","cards":["#
                    + cards.joined(separator: ",") + "]}}")
        }
        let (store, server) = store([
            answer("Here are 2 plans for Noah.", [card("Dinner with Noah"), card("Run with Noah")])
        ])
        await store.send("Dinner and a run with Noah Fri")
        server.then(answer("Here's the run again.", [card("Run with Noah")]))
        await store.send("show me the run")
        let line = try #require(store.items.last { if case .nudge = $0.body { true } else { false } })
        let run = try #require(store.items.last)
        #expect(store.timeOffer(after: line.id) == run.id)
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

    /// A message sent while Nudge is still answering waits in the box, after what's already there. Break: the words
    /// cleared and never sent, or written over what you'd typed (from /code-review).
    @Test func aMessageWhileNudgeAnswersWaitsInTheBox() async {
        let held = FakeServer.Held(Self.dinner(on: "2026-12-18"))
        let (store, server) = store([.held(held)])
        let first = Task { await store.send("Dinner with Noah Fri 7") }
        await held.sent()
        store.draft = "call Mom"
        await store.send("and remind me at 6")
        #expect(store.draft == "call Mom\nand remind me at 6")
        held.release()
        await first.value
        #expect(server.requests.count == 1)
    }

    /// Clear chat (or a sign-out) while Nudge answers: the answer is dropped, so nothing comes back into the new chat.
    /// Break: the old answer written into the fresh chat (from /code-review).
    @Test func anAnswerAfterNewChatIsDropped() async {
        let held = FakeServer.Held(Self.dinner(on: "2026-12-18"))
        let (store, _) = store([.held(held)])
        let sending = Task { await store.send("Dinner with Noah Fri 7") }
        await held.sent()
        store.clear()
        held.release()
        await sending.value
        #expect(store.items.isEmpty)
    }

    /// With the app open all night, Nudge still starts fresh at 3 AM: yesterday stays in the chat under its divider,
    /// and only today's part goes back (spec 010, "What the AI reads"). Break: last night's cards and turns sent today
    /// (from /code-review), yesterday's messages gone, or today's first message without its divider.
    @Test func nudgeStartsFreshAt3AMAndYesterdayStays() async throws {
        let now = Now(atNoon: true)
        let server = FakeServer([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20")])
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: { now.date }, clock: ManualClock())
        await store.send("Dinner with Noah Fri 7")
        let yesterday = store.items
        now.date = now.date.addingTimeInterval(24 * 3600)
        store.startFreshIfNewDay()
        #expect(store.items == yesterday)
        #expect(store.turns.isEmpty)
        #expect(store.openCards.isEmpty)

        await store.send("Lunch with Noah Sun")
        let sent = try sent(server, 1)
        #expect((sent["turns"] as? [Any])?.isEmpty ?? true)
        #expect(sent["cards"] == nil || (sent["cards"] as? [Any])?.isEmpty == true)
        let days = store.items.compactMap { if case .day(let day) = $0.body { day } else { nil } }
        #expect(days == [ChatDay.of(now.date.addingTimeInterval(-24 * 3600)), ChatDay.of(now.date)])
        #expect(store.items.prefix(yesterday.count) == yesterday[...])
    }

    /// Yesterday's cards as one line each, and only yesterday's (spec 010, "History"). Break: a saved card's line losing
    /// its status, a not-saved one losing its kind, or today's cards shrunk.
    @Test func yesterdaysCardsShowAsOneLine() async throws {
        let now = Now(atNoon: true)
        let server = FakeServer([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-20")])
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: { now.date }, clock: ManualClock())
        await store.send("Dinner with Noah Fri 7")
        let yesterdays = try #require(store.items.first { if case .card = $0.body { true } else { false } })
        now.date = now.date.addingTimeInterval(24 * 3600)
        await store.send("Lunch with Noah Sun")
        let todays = try #require(store.items.last { if case .card = $0.body { true } else { false } })
        #expect(store.earlier.contains(yesterdays.id))
        #expect(!store.earlier.contains(todays.id))

        guard case .card(let card, _) = yesterdays.body else { return }
        #expect(
            ChatWords.historyLine(card, saved: nil, today: "2026-12-19") == ("Not saved", "Promise · \(card.what)", ""))
        // Kept as "Today" the day it was saved; the next day it can't still say so.
        #expect(
            ChatWords.historyLine(card, saved: "Promised · Dinner with Noah · Today, 7 PM", today: "2026-12-19")
                == ("Promised", "Dinner with Noah", "Fri 18, 7 PM"))
    }

    /// Past 3 AM, yesterday's lines have nothing left to tap: no "Add a time?" on a card Nudge no longer reads, and no
    /// "Try again" for a message that's gone (from /code-review). Break: either one still there.
    @Test func yesterdaysOffersAndTryAgainGo() async throws {
        let now = Now(atNoon: true)
        let noTime = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"Here's a plan for Noah.","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"2026-12-18","countsAs":"meet_up","friendIds":["n1"],"unknownNames":[],
            "pings":[]}]}}
            """)
        let server = FakeServer([noTime, .offline])
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: { now.date }, clock: ManualClock())
        await store.send("Dinner with Noah Friday")
        let line = try #require(store.items.first { $0.isNudgeLine })
        #expect(store.timeOffer(after: line.id) != nil)
        await store.send("Coffee with Sam")
        #expect(store.items.contains { $0.isAppLine })
        now.date = now.date.addingTimeInterval(24 * 3600)
        store.startFreshIfNewDay()
        #expect(store.timeOffer(after: line.id) == nil)
        #expect(!store.items.contains { $0.isAppLine })
    }

    /// The dividers' words. Break: "Yesterday" on a day two days back, or a date moved a day by the time zone.
    @Test func dividersSayTodayYesterdayThenTheDate() {
        #expect(ChatWords.dayTitle("2026-12-22", today: "2026-12-22") == "Today")
        #expect(ChatWords.dayTitle("2026-12-21", today: "2026-12-22") == "Yesterday")
        #expect(ChatWords.dayTitle("2026-12-20", today: "2026-12-22") == "Sun, Dec 20")
        #expect(ChatWords.dayTitle("2026-11-30", today: "2026-12-01") == "Yesterday")
    }

    /// Tapping the action bar opens the whole chat within an hour of your last message, and the light open (the box
    /// alone) the first time, after an hour with no message, after Clear chat and after 3 AM (spec 010, "Light or the
    /// whole chat"); words waiting in the chat's box reopen it. Break: the bar always opening the box, the whole chat
    /// after an hour or from yesterday, or waiting words hidden behind the box (from /code-review).
    @Test func theActionBarOpensTheWholeChatWithinTheHour() async {
        let now = Now(atNoon: true)
        let server = FakeServer([Self.dinner(on: "2026-12-18"), Self.dinner(on: "2026-12-18")])
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            now: { now.date }, clock: ManualClock())
        #expect(!store.reopens())
        store.draft = "Dinner with"
        #expect(store.reopens())
        store.draft = ""
        await store.send("Dinner with Noah Fri 7")
        now.date = now.date.addingTimeInterval(59 * 60)
        #expect(store.reopens())
        now.date = now.date.addingTimeInterval(2 * 60)
        #expect(!store.reopens(), "An hour with no message: the light open")
        await store.send("Dinner with Noah Fri 7")
        store.clear()
        #expect(!store.reopens())
    }

    /// The hour counts from the last message even after the app closes. Break: a reopened app always opening the box,
    /// or always the whole chat.
    @Test func theHourIsKeptWithTheChat() async {
        let now = Now(atNoon: true)
        let first = ChatStore(
            api: APIClient.make(
                config: config, transport: FakeServer([Self.dinner(on: "2026-12-18")]), accessToken: { realToken }),
            defaults: defaults, now: { now.date }, clock: ManualClock())
        await first.send("Dinner with Noah Fri 7")
        now.date = now.date.addingTimeInterval(30 * 60)
        let again = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults, now: { now.date }, clock: ManualClock())
        #expect(again.reopens())
        now.date = now.date.addingTimeInterval(31 * 60)
        #expect(!again.reopens())
    }

    /// A message at 2:40 AM, the bar tapped at 3:10: a new Nudge day, so the light open, with the app left open or
    /// reopened (spec 010, "Light or the whole chat"). Break: last night's whole chat opening within its hour.
    @Test func theActionBarOpensTheBoxAfter3AM() async throws {
        let now = Now()
        now.date = try #require(Calendar.current.date(bySettingHour: 2, minute: 40, second: 0, of: now.date))
        let open = { (answers: [FakeServer.Answer]) in
            ChatStore(
                api: APIClient.make(config: config, transport: FakeServer(answers), accessToken: { realToken }),
                defaults: defaults, now: { now.date }, clock: ManualClock())
        }
        let store = open([Self.dinner(on: "2026-12-18")])
        await store.send("Dinner with Noah Fri 7")
        now.date = now.date.addingTimeInterval(10 * 60)
        #expect(store.reopens())
        now.date = now.date.addingTimeInterval(20 * 60)
        #expect(!open([]).reopens(), "Reopened after 3 AM")
        #expect(!store.reopens(), "Left open past 3 AM")
    }

    /// Clear chat (and a sign-out) takes the words not sent yet too, and a card still being saved writes nothing back.
    /// Break: the box's words still there, or on the phone again once the save finishes.
    @Test func clearChatTakesTheWordsNotSentYet() async throws {
        let held = FakeServer.Held(.json(.created, Self.bubble))
        let (store, _) = store([Self.dinner(on: "2026-12-18"), .held(held), .json(.noContent, "{}")])
        await store.send("Dinner with Noah Fri 7")
        let card = try #require(store.items.last)
        let saving = Task { await store.save(card.id, savedWords: "Promised") }
        await held.sent()
        store.draft = "Something private"
        store.clear()
        #expect(store.draft.isEmpty)
        held.release()
        await saving.value
        let (reopened, _) = self.store([])
        #expect(reopened.draft.isEmpty)
        #expect(reopened.items.isEmpty)
    }

    /// Clear chat while Allow is on its way: the message that waited is gone, so it's never sent. Break: the cleared
    /// words sent, and back in the chat.
    @Test func clearChatWhileAllowingSendsNothing() async {
        let held = FakeServer.Held(.json(.noContent, ""))
        let (store, server) = store([Self.outcome("no_consent"), .held(held), Self.dinner(on: "2026-12-18")])
        await store.send("Dinner with Noah Fri 7")
        let allowing = Task { await store.allow() }
        await held.sent()
        store.clear()
        held.release()
        await allowing.value
        #expect(server.requests.map(\.path) == ["/v1/agent/messages", "/v1/agent/consent"])
        #expect(store.items.isEmpty)
    }

    /// Closing and reopening keeps the chat, the next day too (spec 010, "History"); only Clear chat empties it.
    /// Break: the chat lost when the app closes or at 3 AM, or Clear chat leaving it on the phone.
    @Test func theChatIsKeptAcrossDaysUntilCleared() async {
        let (first, _) = store([Self.dinner(on: "2026-12-18")])
        await first.send("Dinner with Noah Fri 7")
        let reopened = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults)
        #expect(reopened.items == first.items)
        let tomorrow = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults, now: { .now.addingTimeInterval(24 * 3600) })
        #expect(tomorrow.items == first.items)
        #expect(tomorrow.turns.isEmpty)
        tomorrow.clear()
        let cleared = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults)
        #expect(cleared.items.isEmpty)
    }
}

/// A clock a test can move forward.
private final class Now: @unchecked Sendable {
    var date = Date.now

    init(atNoon: Bool = false) {
        // Noon, so an hour forward never crosses 3 AM.
        if atNoon, let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date) { date = noon }
    }
}

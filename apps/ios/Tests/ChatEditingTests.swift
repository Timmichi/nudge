import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a chat card by hand (spec 010, "Changing a card by hand"): each rule as the card shows it. The server only
/// proposes the card; nothing here calls it again.
@MainActor struct ChatEditingTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "chat-edit-\(UUID().uuidString)")!

    /// The chat with Nudge's "Dinner with Noah" card: Fri, Dec 18, no time unless given, nothing needed unless given.
    private func chat(time: String? = nil, needed: [String] = [], replies: [FakeServer.Answer] = []) async
        -> (ChatStore, FakeServer)
    {
        let time = time.map { "\"\($0)\"" } ?? "null"
        let needed = needed.map { "\"\($0)\"" }.joined(separator: ",")
        let card = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"Here's a plan for Noah.","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"2026-12-18","time":\(time),"countsAs":"meet_up","friendIds":["n1"],
            "unknownNames":[],"pings":[],"needed":[\(needed)]}]}}
            """)
        let server = FakeServer([card] + replies)
        let store = ChatStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), defaults: defaults,
            clock: ManualClock())
        store.today = { "2026-12-16" }
        store.name = { ["n1": "Noah", "s1": "Sam"][$0] ?? "a friend" }
        await store.send("Dinner with Noah Friday")
        return (store, server)
    }

    private func card(_ store: ChatStore) throws -> (id: UUID, card: ProposedCard) {
        let item = try #require(store.items.first { if case .card(_, nil) = $0.body { true } else { false } })
        guard case .card(let card, nil) = item.body else { throw CancellationError() }
        return (item.id, card)
    }

    /// The words change on the card as they're typed, and ✓ keeps them: the card glows, and no line is added to the
    /// chat. Break: the card waiting for ✓ to show the words, a "New words" line in the chat, or no glow.
    @Test func typedWordsShowAtOnceAndKeep() async throws {
        let (store, _) = await chat()
        let id = try card(store).id
        let lines = store.items.count
        store.startEditing(id, .what)
        #expect(store.editWords == "Dinner with Noah")
        store.type("Dinner with Noah at Lucia's")
        #expect(try card(store).card.what == "Dinner with Noah at Lucia's")
        store.keepEdit()
        #expect(try card(store).card.what == "Dinner with Noah at Lucia's")
        #expect(store.lit[id] == [.what])
        #expect(store.items.count == lines)
        #expect(store.edit == nil)
    }

    /// × puts the card back as it was, with no glow. Break: × keeping what was typed, or the card glowing as changed.
    @Test func putBackLeavesTheCardAsItWas() async throws {
        let (store, _) = await chat()
        let (id, before) = try card(store)
        store.startEditing(id, .what)
        store.type("Lunch")
        store.putBack()
        #expect(try card(store).card == before)
        #expect(store.lit[id] == nil)
    }

    /// Words left empty get their old words back (a promise needs words). Break: a card kept with no words.
    @Test func emptyWordsComeBack() async throws {
        let (store, _) = await chat()
        let id = try card(store).id
        store.startEditing(id, .what)
        store.type("  ")
        store.keepEdit()
        #expect(try card(store).card.what == "Dinner with Noah")
    }

    /// The words stop at 40 characters, as when you type a promise, and the box is cut to match. Break: a 41st
    /// character on the card, or the box still showing 45.
    @Test func wordsStopAt40() async throws {
        let (store, _) = await chat()
        store.startEditing(try card(store).id, .what)
        store.type(String(repeating: "a", count: 45))
        #expect(try card(store).card.what.count == 40)
        store.fitBox()
        #expect(store.editWords.count == 40)
    }

    /// Words typed for a card Nudge needed them for make Promise it ready. Break: "Needed" staying on the words, so
    /// Promise it never wakes (from /code-review).
    @Test func typingTheNeededWordsMakesItReady() async throws {
        let (store, _) = await chat(needed: ["what"])
        let id = try card(store).id
        #expect(try !card(store).card.ready)
        store.startEditing(id, .what)
        store.type("Dinner at Lucia's")
        store.keepEdit()
        #expect(try card(store).card.ready)
    }

    /// No part opens while Nudge's answer is on its way (here, waiting on the AI's OK), so the answer can't change
    /// the card under your hands. Break: a tray opening while Nudge answers.
    @Test func nothingOpensWhileNudgeAnswers() async throws {
        let (store, _) = await chat(replies: [.json(.ok, #"{"outcome":"no_consent"}"#)])
        await store.send("make it Sunday")
        store.startEditing(try card(store).id, .day)
        #expect(store.editedCard == nil)
    }

    /// A pick on an open tray that nobody kept isn't saved on the phone: the chat comes back as it was. Break: the
    /// 6 PM the time wheel sets on opening showing on the card after the app was closed (from /code-review).
    @Test func anUnkeptPickIsNotSaved() async throws {
        let (store, _) = await chat()
        store.startEditing(try card(store).id, .time)
        store.pick(time: "18:00")
        store.keep()
        let reopened = ChatStore(
            api: APIClient.make(config: config, transport: FakeServer([]), accessToken: { realToken }),
            defaults: defaults, clock: ManualClock())
        let shown = reopened.items.compactMap { if case .card(let card, nil) = $0.body { card } else { nil } }
        #expect(shown.first?.time == nil)
    }

    /// A day tapped on the tray shows on the card at once, but a tap on the chat puts it back: only ✓ keeps a tray's
    /// pick. Break: a day tapped just to look at what's on it being kept.
    @Test func aTrayKeepsOnlyOnTheTick() async throws {
        let (store, _) = await chat()
        let id = try card(store).id
        store.startEditing(id, .day)
        store.pick(day: "2026-12-19")
        #expect(try card(store).card.day == "2026-12-19")
        store.leave()
        #expect(try card(store).card.day == "2026-12-18")

        store.startEditing(id, .day)
        store.pick(day: "2026-12-19")
        store.keepEdit()
        #expect(try card(store).card.day == "2026-12-19")
    }

    /// Typed words are kept by a tap on the chat (only a tray waits for ✓). Break: leaving the words box throwing
    /// them away.
    @Test func aTapOutsideKeepsTypedWords() async throws {
        let (store, _) = await chat()
        store.startEditing(try card(store).id, .details)
        store.type("Bring the photos")
        store.leave()
        #expect(try card(store).card.details == "Bring the photos")
    }

    /// A day picked for a card Nudge needed one for makes Promise it ready. Break: "Needed" staying after a day is
    /// picked, so Promise it never wakes.
    @Test func pickingTheNeededDayMakesItReady() async throws {
        let (store, _) = await chat(needed: ["day"])
        let id = try card(store).id
        #expect(try !card(store).card.ready)
        store.startEditing(id, .day)
        store.pick(day: "2026-12-19")
        store.keepEdit()
        #expect(try card(store).card.ready)
    }

    /// The time wheel and "Remove the time". Break: the time not reaching the card, or Remove leaving it.
    @Test func theTimeCanBeSetAndRemoved() async throws {
        let (store, _) = await chat(time: "19:00")
        let id = try card(store).id
        store.startEditing(id, .time)
        store.pick(time: "19:30")
        store.keepEdit()
        #expect(try card(store).card.time == "19:30")
        store.startEditing(id, .time)
        store.pick(time: nil)
        store.keepEdit()
        #expect(try card(store).card.time == nil)
    }

    /// While a part is open Promise it waits and nothing goes to Nudge; what you'd half typed is still in the box
    /// after. Break: a save with the half-made change, a message sent mid-change, or the box losing your words.
    @Test func nothingGoesWhileAPartIsOpen() async throws {
        let (store, server) = await chat()
        let id = try card(store).id
        store.draft = "also remind me"
        store.startEditing(id, .day)
        await store.save(id, savedWords: "Promised")
        await store.send("make it Sunday")
        #expect(server.requests.count == 1)
        #expect(store.draft.contains("make it Sunday"))
        store.putBack()
        #expect(store.draft.hasPrefix("also remind me"))
    }

    /// After a change by hand, an earlier message's Undo on that card says why it can't. Break: Undo silently
    /// dropping your change, or the "Undo its newest change first" words for a change that has no Undo.
    @Test func undoAfterAChangeByHandSaysSo() async throws {
        let sunday = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"Moved it.","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"2026-12-20","time":null,"countsAs":"meet_up","friendIds":["n1"],
            "unknownNames":[],"pings":[],"needed":[]}]}}
            """)
        let (store, _) = await chat(replies: [sunday])
        await store.send("make it Sunday")
        let id = try card(store).id
        store.startEditing(id, .time)
        store.pick(time: "19:00")
        store.keepEdit()
        let you = try #require(
            store.items.first { if case .you("make it Sunday", _, _) = $0.body { true } else { false } })
        store.undo(you.id)
        #expect(try card(store).card.time == "19:00")
        #expect(store.items.last?.body == .nudge(line: ChatWords.changedByHand, fromAI: false, turn: nil))
    }
}

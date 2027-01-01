import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Changing a chat card by hand (spec 010, "Changing a card by hand"): each rule as the card shows it. The server only
/// proposes the card; nothing here calls it again.
@MainActor struct ChatEditingTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let defaults = UserDefaults(suiteName: "chat-edit-\(UUID().uuidString)")!

    /// The chat with Nudge's "Dinner with Noah" card: Fri, Dec 18 unless given, no time unless given, nothing needed
    /// unless given; `guessed` is the card's guess as the server sends it (`{"day":"this weekend"}`).
    private func chat(
        day: String = "2026-12-18", time: String? = nil, friends: [String] = ["n1"], needed: [String] = [],
        unknown: [String] = [], guessed: String? = nil, replies: [FakeServer.Answer] = []
    ) async
        -> (ChatStore, FakeServer)
    {
        let time = time.map { "\"\($0)\"" } ?? "null"
        let friends = friends.map { "\"\($0)\"" }.joined(separator: ",")
        let needed = needed.map { "\"\($0)\"" }.joined(separator: ",")
        let unknown = unknown.map { "\"\($0)\"" }.joined(separator: ",")
        let card = FakeServer.Answer.json(
            .ok,
            """
            {"outcome":"answered","line":"Here's a plan for Noah.","answer":{"kind":"cards","cards":[{"kind":"promise",
            "what":"Dinner with Noah","day":"\(day)","time":\(time),"countsAs":"meet_up","friendIds":[\(friends)],
            "unknownNames":[\(unknown)],"pings":[],"needed":[\(needed)]\(guessed.map { ",\"guessed\":\($0)" } ?? "")}]}}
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

    /// Who follows the New promise sheet: taking the last friend off asks "Who's it for?" and Promise it waits.
    /// Break: a card with nobody on it sent to be saved (the server answers 400).
    @Test func whoFollowsTheSheetsRules() async throws {
        let (store, _) = await chat()
        let id = try card(store).id
        store.startEditing(id, .friends)
        store.tapFace("n1")
        store.keepEdit()
        let words = ChatCardWords(try card(store).card, name: store.name, today: "2026-12-16")
        #expect(words.who == "Who's it for?")
        #expect(try !card(store).card.ready)

        store.startEditing(id, .friends)
        store.tapFace("s1")
        store.keepEdit()
        #expect(try card(store).card.friendIds == ["s1"])
        #expect(try card(store).card.ready)
    }

    /// Noah taken off while the words still say "with Noah": "Remove the name" takes it out. Break: the offer missing,
    /// or the words keeping Noah's name after it.
    @Test func removeTheNameTakesItOutOfTheWords() async throws {
        let (store, _) = await chat()
        store.startEditing(try card(store).id, .friends)
        store.tapFace("s1")
        store.tapFace("n1")
        #expect(store.namesLeftInWords == ["Noah"])
        store.removeNamesFromWords()
        #expect(try card(store).card.what == "Dinner")
        #expect(store.namesLeftInWords.isEmpty)
    }

    /// Counts as from its menu: picking is the change, and it glows. Break: the pick needing a ✓, or no glow.
    @Test func countsAsChangesOnThePick() async throws {
        let (store, _) = await chat()
        let id = try card(store).id
        store.pick(countsAs: .call, on: id)
        #expect(try card(store).card.countsAs == "call")
        #expect(store.lit[id] == [.countsAs])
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

    /// "Add a time?" follows Nudge's line only while its card has no time and Nudge needs nothing else. Break: the
    /// offer on a card that has a time, staying once a time is added, or a second question under a card that waits
    /// for its day.
    @Test func addATimeIsOfferedOnlyWithoutATime() async throws {
        let (store, _) = await chat()
        let line = try #require(store.items.first { if case .nudge(_, true, _) = $0.body { true } else { false } })
        let id = try card(store).id
        #expect(store.timeOffer(after: line.id) == id)
        store.startEditing(id, .time)
        store.pick(time: "19:00")
        store.keepEdit()
        #expect(store.timeOffer(after: line.id) == nil)

        let (waiting, _) = await chat(needed: ["day"])
        let asks = try #require(waiting.items.first { if case .nudge(_, true, _) = $0.body { true } else { false } })
        #expect(waiting.timeOffer(after: asks.id) == nil)
    }

    /// A tap the sheet's rules refuse changes nothing: a sixth friend isn't added, and the card's "Who is Lily?" stays.
    /// Break: a refused tap clearing the name Nudge asked about.
    @Test func aRefusedTapChangesNothing() async throws {
        let (store, _) = await chat(friends: ["n1", "s1", "p1", "l1", "m1"], unknown: ["Lily"])
        let (id, before) = try card(store)
        store.startEditing(id, .friends)
        store.tapFace("j1")
        #expect(try card(store).card == before)
    }

    /// "Add Lily" (spec 010, "Adding a friend from "Who is Lily?""): one dinner and its reminder both ask, so it's offered
    /// once, and adding Lily puts them on both, beside Noah, with nothing left to ask. Break: a button on each card, the
    /// reminder still asking, or Noah taken off the dinner.
    @Test func addingLilyPutsThemOnEveryCardThatAsked() async throws {
        let store = ChatStore(
            api: APIClient.make(
                config: config,
                transport: FakeServer([
                    .json(
                        .ok,
                        """
                        {"outcome":"answered","line":"Who is Lily?","answer":{"kind":"cards","cards":[
                        {"kind":"promise","what":"Dinner with Noah and Lily","day":"2026-12-18","countsAs":"meet_up",
                        "friendIds":["n1"],"unknownNames":["Lily"],"pings":[],"needed":[]},
                        {"kind":"reminder","what":"Book dinner with Lily","happensOn":"2026-12-18","friendIds":[],
                        "unknownNames":["Lily"],"pings":[],"needed":[]}]}}
                        """)
                ]), accessToken: { realToken }), defaults: defaults, clock: ManualClock())
        store.today = { "2026-12-16" }
        await store.send("Dinner with Noah and Lily Friday, and remind me to book it")
        func cards() -> [(id: UUID, card: ProposedCard)] {
            store.items.compactMap { if case .card(let card, nil) = $0.body { ($0.id, card) } else { nil } }
        }
        #expect(cards().map { store.namesToAdd(on: $0.id, friends: ["Noah"]) } == [["Lily"], []])
        #expect(cards().allSatisfy { !$0.card.ready })

        store.added("l1", for: "Lily")
        #expect(cards().map(\.card.friendIds) == [["n1", "l1"], ["l1"]])
        #expect(cards().allSatisfy { $0.card.ready })
        #expect(cards().allSatisfy { store.namesToAdd(on: $0.id, friends: ["Noah", "Lily"]).isEmpty })
    }

    /// No "Add Sam" when Sam is a friend's first name ("Which Sam do you mean?"). Break: a second Sam added by mistake.
    @Test func noAddForAFriendsOwnName() async throws {
        let (store, _) = await chat(friends: [], unknown: ["sam", "Lily"])
        #expect(store.namesToAdd(on: try card(store).id, friends: ["Sam", "Sam", "Noah"]) == ["Lily"])
    }

    /// A card with 5 friends can't take a sixth. Break: "Add Lily" making a promise the server refuses.
    @Test func noAddOnAFullCard() async throws {
        let (store, _) = await chat(friends: ["n1", "s1", "p1", "l1", "m1"], unknown: ["Lily"])
        #expect(store.namesToAdd(on: try card(store).id, friends: ["Noah"]).isEmpty)
    }

    /// A guessed day (spec 010, "A guessed day or time"): the card shows it with a "?", the tray says what Nudge read, ×
    /// keeps the guess, and ✓ on the same day makes it yours. Break: the "?" staying after ✓, the tray not saying what
    /// Nudge read, or × losing the "?".
    @Test func keepingTheGuessedDayMakesItYours() async throws {
        let (store, _) = await chat(day: "2026-12-19", guessed: #"{"day":"this weekend"}"#)
        let id = try card(store).id
        #expect(try card(store).card.guessedParts == [.day])

        store.startEditing(id, .day)
        let edit = try #require(store.edit)
        #expect(ChatCardTray.guessLine(edit, now: try card(store).card) == "A guess from “this weekend”")
        store.putBack()
        #expect(try card(store).card.guessedParts == [.day])

        store.startEditing(id, .day)
        store.keepEdit()
        #expect(try card(store).card.guessedParts.isEmpty)
        #expect(try card(store).card.day == "2026-12-19")
    }

    /// A guessed time gets the same "?" (Tim, 2026-12-21). Picking another day drops only the day's "?", at once; the
    /// time's goes once you pick a time. Break: the "?" staying on a day you picked, or the time's going with the day's.
    @Test func pickingADayOrTimeDropsOnlyItsGuess() async throws {
        let (store, _) = await chat(
            day: "2026-12-19", time: "19:30", guessed: #"{"day":"this weekend","time":"after 7"}"#)
        let id = try card(store).id
        store.startEditing(id, .day)
        store.pick(day: "2026-12-20")
        #expect(try card(store).card.guessedParts == [.time])
        let picked = try #require(store.edit)
        #expect(ChatCardTray.guessLine(picked, now: try card(store).card) == nil)
        store.keepEdit()

        store.startEditing(id, .time)
        let edit = try #require(store.edit)
        #expect(ChatCardTray.guessLine(edit, now: try card(store).card) == "A guess from “after 7”")
        store.pick(time: "19:00")
        store.keepEdit()
        #expect(try card(store).card.guessedParts.isEmpty)
    }

    /// The tray's line about who the card is for. Break: "Was Who's it for?" when the card had nobody, or "Nobody
    /// picked yet" once you've picked someone.
    @Test func theTraySaysWhoItWasFor() async throws {
        let (store, _) = await chat(friends: [], needed: ["friends"])
        let (id, nobody) = try card(store)
        store.startEditing(id, .friends)
        #expect(ChatCardTray.whoLine(before: nobody, now: nobody, name: store.name) == "Nobody picked yet")
        store.tapFace("s1")
        let picked = try card(store).card
        #expect(ChatCardTray.whoLine(before: nobody, now: picked, name: store.name) == "Sam")
        #expect(ChatCardTray.whoLine(before: picked, now: nobody, name: store.name) == "Was Sam")
    }

    /// Time of day on the card (specs/012-reminders, point 7): a part of the day is picked with one tap and takes the
    /// time's place, the picked one tapped again comes off, and a time takes the part's place. Break: a card with both,
    /// which the server refuses, or the time tray opening for a part.
    @Test func aPartOfTheDayAndATimeReplaceEachOther() async throws {
        let (store, _) = await chat(time: "19:30", guessed: #"{"time":"after 7"}"#)
        let id = try card(store).id
        store.pick(part: .evening, on: id)
        #expect(try card(store).card.partOfDay == .evening)
        #expect(try card(store).card.time == nil)
        #expect(try card(store).card.guessedParts.isEmpty)
        #expect(store.lit[id] == [.time])
        #expect(store.edit == nil)

        store.pick(part: .evening, on: id)
        #expect(try card(store).card.partOfDay == nil)

        store.pick(part: .morning, on: id)
        store.startEditing(id, .time)
        store.pick(time: "18:00")
        store.keepEdit()
        #expect(try card(store).card.time == "18:00")
        #expect(try card(store).card.partOfDay == nil)
    }

    /// A part of the day is saved with the promise, and the card's line reads the reminder the save will get. Break: the
    /// promise saved with no part, or "No reminder" on a card that will remind you.
    @Test func thePartOfTheDayIsSaved() async throws {
        let (store, server) = await chat(
            day: "2099-12-18",
            replies: [
                .json(.ok, #"{"pings":[{"day":"2099-12-11","time":"09:00"},{"day":"2099-12-18","time":"17:00"}]}"#),
                .json(.conflict, #"{"error":"conflict"}"#),
            ])
        let id = try card(store).id
        store.pick(part: .evening, on: id)
        await store.readUsualPings(try card(store).card)
        #expect(server.requests.last?.path?.contains("partOfDay=evening") == true)
        #expect(store.remindMe(try card(store).card)?.map(\.time) == ["09:00", "17:00"])

        await store.save(id, savedWords: "Promised")
        let body = try #require(server.bodies.last?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["partOfDay"] as? String == "evening")
        #expect(sent["time"] == nil)
    }

    /// Nudge isn't told about a part of the day picked by hand, so its next answer can't mean to take it off; a time it
    /// was told does. Break: "make it Saturday" quietly dropping the evening and its reminder.
    @Test func nudgesAnswerKeepsThePartYouPicked() async throws {
        func answer(_ day: String, time: String) -> FakeServer.Answer {
            .json(
                .ok,
                """
                {"outcome":"answered","line":"Here's the updated plan.","answer":{"kind":"cards","cards":[{
                "kind":"promise","what":"Dinner with Noah","day":"\(day)","time":\(time),"countsAs":"meet_up",
                "friendIds":["n1"],"unknownNames":[],"pings":[],"needed":[]}]}}
                """)
        }
        let (store, _) = await chat(replies: [
            answer("2026-12-19", time: "null"), answer("2026-12-19", time: #""19:00""#),
        ])
        store.pick(part: .evening, on: try card(store).id)
        await store.send("make it Saturday")
        #expect(try card(store).card.day == "2026-12-19")
        #expect(try card(store).card.partOfDay == .evening)
        await store.send("at 7")
        #expect(try card(store).card.time == "19:00")
        #expect(try card(store).card.partOfDay == nil)
    }
}

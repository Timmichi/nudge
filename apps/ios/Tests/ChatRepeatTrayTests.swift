import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The "How it repeats" tray over a card in the chat (specs/016-repeats, rule 10), on the cards of `ChatRepeatsTests`.
@MainActor struct ChatRepeatTrayTests {
    private typealias Chat = ChatRepeatsTests

    /// `pick` tapped on the open tray.
    private func choose(_ pick: RepeatPick?, _ store: ChatStore) throws {
        var tray = try #require(store.edit?.repeats)
        tray.choose(pick)
        store.pick(repeats: tray)
    }

    // The card shows each pick at once, on the first day it comes on, its ping going with it; ✓ keeps it and × puts it
    // back. Break: the card on Tuesday for "Every Fri", a ping left on the old day, or × keeping the pick.
    @Test func aPickShowsAtOnceAndTheDayFollows() async throws {
        let (store, _) = await Chat.chat(Chat.gym(pings: #"{"day":"2036-12-22","time":"20:00"}"#))
        let (id, before) = try Chat.card(store)
        store.startEditing(id, .repeats)
        #expect(try Chat.card(store).card == before)
        try choose(.init(every: .week, weekdays: [5]), store)
        let shown = try Chat.card(store).card
        #expect(shown.repeatsRow == "Every Fri")
        #expect(shown.day == "2036-12-26")
        #expect(shown.pings == [.init(day: "2036-12-25", time: "20:00")])
        store.putBack()
        #expect(try Chat.card(store).card == before)

        store.startEditing(id, .repeats)
        try choose(.init(every: .day), store)
        store.keepEdit()
        #expect(try Chat.card(store).card.repeatsRow == "Every day")
        #expect(store.lit[id] == [.repeats])
        #expect(ChatStore.edited(from: before, to: try Chat.card(store).card) == ["repeat"])
    }

    // "Repeats?" opens the tray at Never, and the card can be saved once ✓ is tapped on any answer. Break: Promise it
    // still waiting after you picked, or × leaving the card saying Never when you never answered.
    @Test func repeatsNeededWaitsForAPick() async throws {
        let (store, _) = await Chat.chat(Chat.gym("", needed: #""repeats""#))
        let id = try Chat.card(store).id
        store.startEditing(id, .repeats)
        #expect(try Chat.card(store).card.repeatsRow == "Never")
        store.putBack()
        #expect(try Chat.card(store).card.repeatsRow == "Repeats?")
        store.startEditing(id, .repeats)
        try choose(.init(every: .week, weekdays: [2]), store)
        store.keepEdit()
        #expect(try Chat.card(store).card.repeatsRow == "Every Tue")
        #expect(try Chat.card(store).card.ready)
    }

    // A reminder set to Never saves as a one-time one, its row still there. Its ping that has passed was fine for a
    // repeat; here it goes from the card too, and the server would refuse it. Break: a repeat made anyway, "Couldn't
    // save", or a card saying "9 AM" for a reminder that never pings.
    @Test func neverSavesOnce() async throws {
        let made =
            #"{"id":"r1","friendId":null,"what":"Take vitamins","details":"","happensOn":"2036-12-17","#
            + #""day":"2036-12-17","pings":[],"promiseId":null,"on":true,"done":false}"#
        let (store, server) = await Chat.chat(
            Chat.vitamins(#"{"every":"day","startsOn":"2026-12-01"}"#, on: "2026-12-01"), then: [.json(.created, made)])
        let id = try Chat.card(store).id
        store.startEditing(id, .repeats)
        try choose(nil, store)
        store.keepEdit()
        #expect(try Chat.card(store).card.repeatsRow == "Never")
        #expect(try Chat.card(store).card.pings.isEmpty)
        await store.save(id, savedWords: "Reminder set")
        let saved = try #require(server.changes.first { $0.hasPrefix("POST /v1/reminders ") })
        #expect(!saved.contains("09:00"))
        #expect(!saved.contains("repeat"))
    }

    // Changing the day by hand on a card that repeats starts it that day, and Every week goes with it. Break: a card
    // saying "Thu 25" and "Every Tue", which makes its first promise five days later than it says.
    @Test func aNewDayStartsTheRepeatThere() async throws {
        let (store, _) = await Chat.chat(Chat.gym(pings: #"{"day":"2036-12-22","time":"20:00"}"#))
        let id = try Chat.card(store).id
        store.startEditing(id, .day)
        store.pick(day: "2036-12-25")
        let card = try Chat.card(store).card
        #expect(card.day == "2036-12-25")
        #expect(card.repeatsRow == "Every Thu")
        #expect(card.pings == [.init(day: "2036-12-24", time: "20:00")])
    }

    // Break: "Every day" on a promise for today said to start tomorrow, as its ping has passed today.
    @Test func thePreviewLeavesOutAPingThatHasPassed() async throws {
        let (passed, _) = await Chat.chat(Chat.gym(pings: #"{"day":"2020-01-01","time":"20:00"}"#))
        #expect(passed.repeatEdit(try Chat.card(passed).card).times == [])
        let (usual, _) = await Chat.chat(Chat.gym())
        #expect(usual.repeatEdit(try Chat.card(usual).card).times == ["17:00"])
    }

    // A reminder's card is changed by talking, except how it repeats. Break: its row not opening the tray, or its other
    // parts opening trays made for promises.
    @Test func aReminderOpensOnlyItsRepeat() async throws {
        let (store, _) = await Chat.chat(Chat.vitamins(#"{"every":"day","startsOn":"2036-12-18"}"#))
        let id = try Chat.card(store).id
        store.startEditing(id, .day)
        #expect(store.edit == nil)
        store.startEditing(id, .repeats)
        try choose(.init(every: .week, weekdays: [1]), store)
        store.keepEdit()
        let card = try Chat.card(store).card
        #expect(card.day == "2036-12-22")
        #expect(card.pings == [.init(day: "2036-12-22", time: "09:00")])
    }
}

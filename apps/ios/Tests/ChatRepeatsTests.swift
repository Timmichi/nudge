import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A promise or a reminder in the chat that repeats (specs/016-repeats, rule 10). Today is Wed, Dec 17 2036, far enough
/// ahead that none of its pings has passed.
@MainActor struct ChatRepeatsTests {
    nonisolated static let everyTuesday = #","repeat":{"every":"week","weekdays":[2],"startsOn":"2036-12-23"}"#

    /// "Gym with June" on Tue, Dec 23 at 6 PM, as the server sends it.
    nonisolated static func gym(_ repeats: String = everyTuesday, pings: String = "", needed: String = "") -> String {
        #"{"kind":"promise","what":"Gym with June","day":"2036-12-23","time":"18:00","countsAs":"meet_up","#
            + #""friendIds":["j1"],"unknownNames":[],"pings":[\#(pings)],"needed":[\#(needed)]\#(repeats)}"#
    }

    /// "Take vitamins", pinging on its day at 9 AM.
    nonisolated static func vitamins(_ repeats: String, on day: String = "2036-12-18") -> String {
        #"{"kind":"reminder","what":"Take vitamins","happensOn":"\#(day)","friendIds":[],"unknownNames":[],"#
            + #""pings":[{"day":"\#(day)","time":"09:00"}],"needed":[],"repeat":\#(repeats)}"#
    }

    /// The chat with Nudge's `card`, then `replies`.
    static func chat(_ card: String, then replies: [FakeServer.Answer] = []) async -> (ChatStore, FakeServer) {
        let server = FakeServer([answer(card)] + replies)
        let store = ChatStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }),
            defaults: UserDefaults(suiteName: "chat-repeats-\(UUID().uuidString)")!, clock: ManualClock())
        store.today = { "2036-12-17" }
        store.name = { _ in "June" }
        await store.send("As said")
        return (store, server)
    }

    static func answer(_ card: String) -> FakeServer.Answer {
        .json(.ok, #"{"outcome":"answered","line":"Here.","answer":{"kind":"cards","cards":[\#(card)]}}"#)
    }

    /// The first card not saved yet.
    static func card(_ store: ChatStore) throws -> (id: UUID, card: ProposedCard) {
        for item in store.items { if case .card(let card, nil) = item.body { return (item.id, card) } }
        throw CancellationError()
    }

    private nonisolated static let readings: [(RepeatPick, String)] = [
        (RepeatPick(every: .day), "Every day"),
        (RepeatPick(every: .week, weekdays: [2]), "Every Tue"),
        (RepeatPick(every: .week, weekdays: [5, 1, 3]), "Mon, Wed, Fri"),
        (RepeatPick(every: .week, weekdays: [0, 6]), "Sat, Sun"),
        (RepeatPick(every: .week, weekdays: [1, 2, 3, 4, 5]), "Weekdays"),
        (RepeatPick(every: .week, weekdays: [0, 1, 2, 3, 4, 5, 6]), "Every day"),
        (RepeatPick(every: .week, interval: 2, weekdays: [2]), "Every 2 weeks on Tue"),
        (RepeatPick(every: .month, monthDay: 1), "Every month on the 1st"),
        (RepeatPick(every: .month, monthDay: 12), "Every month on the 12th"),
        (RepeatPick(every: .month, monthDay: 22), "Every month on the 22nd"),
        (RepeatPick(every: .month, monthDay: 31), "Every month on the 31st"),
    ]

    // Rule 10 and rule 1: the words on the card are the server's own (its examples in rules/repeats.test.ts). Break: the
    // chat's card saying "Tue, Thu" where the promise it makes says "Every 2 weeks on Tue, Thu", or "22th".
    @Test(arguments: readings)
    func aRepeatReadsAsTheServerSaysIt(_ pick: RepeatPick, _ words: String) {
        #expect(pick.words == words)
    }

    // Rule 10: the card shows how it repeats, and waits when Nudge can't tell. Break: "Every Tue" missing from the card,
    // a one-time card with a Repeats row, or Promise it working before "Repeats?" is answered.
    @Test func theCardShowsHowItRepeats() async throws {
        let (weekly, _) = await Self.chat(Self.gym())
        #expect(try Self.card(weekly).card.repeatsRow == "Every Tue")
        #expect(try Self.card(weekly).card.ready)
        let (once, _) = await Self.chat(Self.gym(""))
        #expect(try Self.card(once).card.repeatsRow == nil)
        let (unsure, _) = await Self.chat(Self.gym("", needed: #""repeats""#))
        #expect(try Self.card(unsure).card.repeatsRow == "Repeats?")
        #expect(try !Self.card(unsure).card.ready)
    }

    // A chat kept on the phone before cards had a repeat still opens. Break: a new field an old card doesn't have
    // failing to load, which empties the chat.
    @Test func aCardKeptBeforeThisStillLoads() throws {
        let old =
            #"{"kind":"promise","what":"Gym with June","details":"","day":"2036-12-23","countsAs":"meet_up","#
            + #""friendIds":["j1"],"unknownNames":[],"pings":[],"needed":[],"saveId":"s1"}"#
        #expect(try JSONDecoder().decode(ProposedCard.self, from: Data(old.utf8)).repeatsRow == nil)
    }

    /// A card, and what saving it sends.
    private nonisolated static let saves: [(String, String)] = {
        let weekly =
            #""repeat":{"every":"week","startsOn":"2036-12-23","weekdays":[2]},"text":"Gym with June""#
        let daily =
            #"{"on":true,"pings":[{"daysBefore":0,"time":"09:00"}]},"repeat":{"every":"day","startsOn":"2036-12-18"},"#
            + #""text":"Take vitamins"}"#
        let promise = #"regulars {"countsAs":"meet_up","friendIds":["j1"],"makes":"promise","remind":"#
        let reminder = #"regulars {"friendIds":[],"makes":"reminder","remind":"#
        return [
            (gym(), promise + #"{"on":true},"# + weekly + #","time":"18:00"}"#),
            (
                gym().replacingOccurrences(of: #""time":"18:00","#, with: ""),
                promise + #"{"on":false},"# + weekly + "}"
            ),
            (
                gym(pings: #"{"day":"2036-12-22","time":"20:00"}"#),
                promise + #"{"on":true,"pings":[{"daysBefore":1,"time":"20:00"}]},"# + weekly + #","time":"18:00"}"#
            ),
            (vitamins(#"{"every":"day","startsOn":"2036-12-18"}"#), reminder + daily),
            (gym(""), "bubbles "),
        ]
    }()

    // Plan "The chat's card": Promise it and Remind me on a card that repeats make the repeat, with its pings as days
    // before each date; a promise with none gets the usual ones, or with no time none. Break: one promise for one
    // Tuesday (the bug this fixes), a ping counted from the wrong day, a 9 AM ping on a card that says "No reminder", or
    // a one-time card saved as a repeat.
    @Test(arguments: saves)
    func aCardThatRepeatsIsSavedAsARepeat(_ card: String, _ request: String) async throws {
        let (store, server) = await Self.chat(card, then: [.json(.created, StopRepeatingTests.regular)])
        await store.save(try Self.card(store).id, savedWords: "Promised")
        #expect(try #require(server.changes.dropFirst().first).hasPrefix("POST /v1/\(request)"))
    }

    // iOS asks to allow notifications after a card that repeats too (specs/012-reminders, decision 7; Tim, 2026-12-28).
    // Break: only one-time cards asking, or none asked for "Take vitamins" every day once its 9 AM has passed today,
    // though it pings tomorrow.
    @Test(arguments: [
        (gym(), true), (vitamins(#"{"every":"day","startsOn":"2036-12-18"}"#), true),
        (vitamins(#"{"every":"day","startsOn":"2020-01-01"}"#, on: "2020-01-01"), true),
        (
            vitamins(#"{"every":"day","startsOn":"2036-12-18"}"#)
                .replacingOccurrences(of: #"{"day":"2036-12-18","time":"09:00"}"#, with: ""), false
        ),
    ])
    func aSavedRepeatThatPingsAsksForNotifications(_ card: String, asks: Bool) async throws {
        let (store, _) = await Self.chat(card, then: [.json(.created, StopRepeatingTests.regular)])
        var asked = false
        store.askToNotify = { asked = true }
        await store.save(try Self.card(store).id, savedWords: "Saved")
        #expect(asked == asks)
    }

    // Plan "The chat's card": the next message carries how the open card repeats, in the card and in Nudge's words, so
    // "make it Wednesdays" changes it. The words come right after the day, where the server looks for them. Break: the
    // repeat left out, so any later message turns the card into one Tuesday.
    @Test func theNextMessageSaysHowItRepeats() async throws {
        let (store, server) = await Self.chat(Self.gym(), then: [Self.answer(Self.gym())])
        await store.send("At 7 instead")
        let sent = try #require(server.changes.last)
        #expect(sent.contains(#""repeat":{"every":"week","startsOn":"2036-12-23","weekdays":[2]}"#))
        #expect(sent.contains(", on 2036-12-23 at 18:00, repeats every tue, counts as meet_up"))
    }

    // The line under your message when talking changed how it repeats, and the row that stays. Break: "No change" when
    // it stopped repeating, or the card getting shorter under your thumb.
    @Test func talkingChangesHowItRepeats() async throws {
        let everyDay = #","repeat":{"every":"day","startsOn":"2036-12-23"}"#
        let (store, _) = await Self.chat(
            Self.gym(), then: [Self.answer(Self.gym(everyDay)), Self.answer(Self.gym(""))])
        let id = try Self.card(store).id
        await store.send("Every day")
        #expect(changes(store) == ["Now every day"])
        #expect(store.lit[id] == [.repeats])
        await store.send("Only the first one")
        #expect(changes(store) == ["Now every day", "Doesn't repeat now"])
        #expect(try Self.card(store).card.repeatsRow == "Never")
    }

    // "Repeats?" stays until it's answered: another change doesn't, "only once" does. Break: "at 7" turning "gym with
    // June more often" into one promise that Promise it saves.
    @Test func anotherChangeStillAsksHowOften() async throws {
        let at7 = Self.gym("").replacingOccurrences(of: "18:00", with: "19:00")
        let (store, _) = await Self.chat(
            Self.gym("", needed: #""repeats""#), then: [Self.answer(at7), Self.answer(at7)])
        await store.send("At 7")
        #expect(try Self.card(store).card.repeatsRow == "Repeats?")
        #expect(try !Self.card(store).card.ready)
        await store.send("Only once")
        #expect(try Self.card(store).card.repeatsRow == "Never")
        #expect(try Self.card(store).card.ready)
    }

    /// "Gym with June" with no time on it, so a part of the day can be picked.
    private nonisolated static func gymAnyTime(_ repeats: String = everyTuesday, needed: String = "") -> String {
        gym(repeats, needed: needed).replacingOccurrences(of: #""time":"18:00","#, with: "")
    }

    // Time of day on a card that repeats (specs/012-reminders, point 7): Evening is saved for every date, with its usual
    // pings. Break: the repeat promised with no part of the day, or with its pings off because it has no clock time.
    @Test func aRepeatIsSavedWithItsPartOfTheDay() async throws {
        let (store, server) = await Self.chat(
            Self.gymAnyTime(), then: [.json(.created, StopRepeatingTests.regular)])
        let id = try Self.card(store).id
        store.pick(part: .evening, on: id)
        await store.save(id, savedWords: "Promised")
        let sent = try #require(server.changes.dropFirst().first)
        #expect(sent.contains(#""partOfDay":"evening","remind":{"on":true},"repeat":{"every":"week""#))
    }

    // Nudge isn't told about a part of the day you picked, so an answer without one didn't change it. Break: "only once"
    // still asking "Repeats?" on a card with Evening picked.
    @Test func onlyOnceAnswersRepeatsWithEveningPicked() async throws {
        let (store, _) = await Self.chat(
            Self.gymAnyTime("", needed: #""repeats""#), then: [Self.answer(Self.gymAnyTime(""))])
        store.pick(part: .evening, on: try Self.card(store).id)
        await store.send("Only once")
        #expect(try Self.card(store).card.repeatsRow == "Never")
        #expect(try Self.card(store).card.partOfDay == .evening)
    }

    // A repeat promised after its usual ping has passed today still pings on its later dates. Break: "No reminder" on a
    // card that pings every Tuesday.
    @Test func aRepeatKeepsItsUsualPings() async throws {
        let passed = #"{"pings":[{"day":"2020-01-01","time":"18:00"}]}"#
        let (weekly, _) = await Self.chat(Self.gym(), then: [.json(.ok, passed)])
        await weekly.readUsualPings(try Self.card(weekly).card)
        #expect(weekly.remindMe(try Self.card(weekly).card) == [.init(day: "2036-12-23", time: "17:00")])
        let (once, _) = await Self.chat(Self.gym(""), then: [.json(.ok, passed)])
        await once.readUsualPings(try Self.card(once).card)
        #expect(once.remindMe(try Self.card(once).card) == [])
    }

    // The usual ping read while the card repeated is still there once it's for one day. Break: no reminder line, and "No
    // reminder" once it's saved, though it pings.
    @Test func aCardMadeForOneDayAgainKeepsItsUsualPing() async throws {
        let usual = #"{"pings":[{"day":"2036-12-23","time":"17:00"}]}"#
        let (store, server) = await Self.chat(Self.gym(), then: [Self.answer(Self.gym(""))])
        server.then(.json(.ok, usual), for: "/v1/reminders/default-pings?for=promise&day=2036-12-23&time=18%3A00")
        await store.readUsualPings(try Self.card(store).card)
        await store.send("Only once")
        #expect(try Self.card(store).card.repeatsRow == "Never")
        #expect(store.remindMe(try Self.card(store).card) == [.init(day: "2036-12-23", time: "17:00")])
    }

    /// Break: a repeat that starts more than a week ahead says it also pings a week before, which only a promise made
    /// that early gets: each date of a repeat is made within the week.
    @Test func aRepeatFarAheadPingsAsEveryDateDoes() async throws {
        let far = Self.gym(#","repeat":{"every":"week","weekdays":[2],"startsOn":"2037-01-06"}"#)
            .replacingOccurrences(of: #""day":"2036-12-23""#, with: #""day":"2037-01-06""#)
        let early = #"{"pings":[{"day":"2036-12-30","time":"09:00"},{"day":"2037-01-06","time":"17:00"}]}"#
        let (store, _) = await Self.chat(far, then: [.json(.ok, early)])
        await store.readUsualPings(try Self.card(store).card)
        #expect(store.remindMe(try Self.card(store).card) == [.init(day: "2037-01-06", time: "17:00")])
    }

    private func changes(_ store: ChatStore) -> [String] {
        store.items.compactMap { if case .you(_, _, let change) = $0.body { change?.words } else { nil } }
    }
}

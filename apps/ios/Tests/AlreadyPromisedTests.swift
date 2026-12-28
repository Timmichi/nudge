import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "You already promised to call Mom on Fri." (specs/008-stars-streak, "A second promise of the same kind"). Today is
/// Wed, Dec 30.
@MainActor struct AlreadyPromisedTests {
    private typealias Promised = WasThatItTests.Promised
    private let helpers = WasThatItTests()

    private static let made = FakeServer.Answer.json(
        .created,
        #"{"id":"new","kind":"promise","nudgeType":null,"text":"Dinner","details":"","countsAs":"meet_up","stars":80,"#
            + #""day":"2026-12-30","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-30","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]}"#)

    private func store(_ promises: [Promised], nudge: String? = nil) async -> (TodayStore, FakeServer) {
        await helpers.store(promises, nudge: nudge)
    }

    // The spec's words. Break: a later promise said without its day, or two friends' names run together.
    @Test(arguments: [
        ("call", "2026-12-30", ["mom"], "You already promised to call Mom today."),
        ("call", "2026-12-31", ["mom"], "You already promised to call Mom tomorrow."),
        ("text", "2027-01-01", ["mom"], "You already promised to text Mom on Fri."),
        ("meet_up", "2026-12-31", ["mom", "leo"], "You already promised to meet up with Mom & Leo tomorrow."),
    ]) func itSaysWhatYouAlreadyPromised(
        _ kind: String, _ day: String, _ friends: [String], _ words: String
    ) async throws {
        let (store, _) = await store([Promised(kind: kind, day: day, friends: friends)])
        let new = try #require(CountsAs(rawValue: kind))
        #expect(store.alreadyPromised(new, with: friends, on: day)?.title == words)
    }

    // "One of that kind open", for a friend the new one is for. Break: a text asked about as the call, or Leo's promise
    // for Mom's.
    @Test func anotherKindOrFriendNeverAsks() async {
        let (store, _) = await store([Promised()])
        #expect(store.alreadyPromised(.text, with: ["mom"], on: "2026-12-30") == nil)
        #expect(store.alreadyPromised(.call, with: ["leo"], on: "2026-12-30") == nil)
        #expect(store.alreadyPromised(.call, with: ["leo", "mom"], on: "2026-12-30")?.friends.map(\.id) == ["mom"])
    }

    // "On the same day" (Tim, 2026-12-27), with Coming up's days after this week. Break: Monday's dinner asked about when
    // you promise a movie on Saturday, a late one asked about, or a promise three weeks away missed on its own day.
    @Test func anotherDayNeverAsks() async {
        let (store, _) = await store([
            Promised(id: "late", day: "2026-12-28", late: 2), Promised(id: "tomorrow", day: "2026-12-31"),
        ])
        store.comingUpPromises = { [Self.call(on: "2027-01-20")] }
        func asked(_ day: String) -> String? { store.alreadyPromised(.call, with: ["mom"], on: day)?.title }
        #expect(asked("2026-12-30") == nil)
        #expect(asked("2026-12-31") == "You already promised to call Mom tomorrow.")
        #expect(asked("2027-01-05") == nil)
        #expect(asked("2027-01-20") == "You already promised to call Mom on Wed Jan 20.")
    }

    // "On any of its dates, and names the first", from "Also promise it?" after a reminder that repeats. It starts today,
    // a Wednesday. Break: only the day it starts on asked about, or a day between its dates.
    @Test func oneThatRepeatsAsksForAnyOfItsDates() async throws {
        let (store, server) = await store([Promised()])
        store.comingUpPromises = { ["2027-01-04", "2027-01-10", "2027-01-17"].map(Self.call) }
        let sundays = Components.Schemas.RepeatInput(every: .week, weekdays: [0], startsOn: "2026-12-30")
        let reminder = ReminderItem(
            id: "r1", friendId: "mom", what: "Call Mom", details: "", day: "2026-12-30", pings: [],
            repeats: "Every Sun", regularId: "g1")
        store.sheet = .askedEvery(try #require(RepeatAsk(reminder, repeats: sundays, friend: Self.momItem)))
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise it", in: view)
            _ = try await VoiceOver.find("You already promised to call Mom on Sun Jan 10.", in: view)
        }
        #expect(server.changes.isEmpty)
    }

    // "Change that one opens it, and nothing new is made", from a nudge's one-tap Promise. It's left from
    // Monday, so its promise would be for today. Break: Monday asked about, or the second promise made before you answer.
    @Test func changeThatOneOpensItAndMakesNothing() async throws {
        let monday = WasThatItTests.nudge("just_in_time").replacingOccurrences(of: "2026-12-30", with: "2026-12-28")
        let (store, server) = await store([Promised()], nudge: monday)
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise", in: view)
            _ = try await VoiceOver.find("You already promised to call Mom today.", in: view)
            try await helpers.press("Change that one", in: view)
            #expect(await eventually { if case .card(.edit) = store.sheet { true } else { false } })
        }
        guard case .card(.edit(let promise)) = store.sheet else { return }
        #expect(promise.id == "call")
        #expect(server.changes.isEmpty)
    }

    // Break: Make another only closing the question.
    @Test func makeAnotherMakesIt() async throws {
        let (store, server) = await store([Promised()], nudge: WasThatItTests.nudge("just_in_time"))
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise", in: view)
            try await helpers.press("Make another", in: view)
            #expect(await eventually { !server.changes.isEmpty })
        }
        #expect(server.changes.first?.hasPrefix("POST /v1/bubbles/nudge/promise ") == true)
        #expect(store.sheet == nil)
    }

    // "Closed, the card is as you left it" (specs/014-quick-promise, point 9). Break: Promise it going straight through,
    // or Back losing what you typed.
    @Test func thePromiseCardAsksInItsPlace() async throws {
        let (store, server) = await store([Promised(kind: "meet_up")])
        store.sheet = .card(.new([Self.mom], text: "Dinner"))
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise it", in: view)
            _ = try await VoiceOver.find("You already promised to meet up with Mom today.", in: view)
            try await helpers.press("Back to Dinner", in: view)
            _ = try await VoiceOver.find("Promise it", in: view)
            #expect(server.changes.isEmpty)
            try await helpers.press("Promise it", in: view)
            // Only the save may take it: the card's own reads can still be on their way.
            server.then(Self.made, for: "/v1/bubbles")
            try await helpers.press("Make another", in: view)
            #expect(await eventually { store.sheet == nil })
        }
        #expect(server.changes.count == 1)
        #expect(server.changes.first?.hasPrefix("POST /v1/bubbles ") == true)
        #expect(server.changes.first?.contains(#""text":"Dinner""#) == true)
    }

    // "Never both": the same words on that day already say "You already have ...". Break: the line, and then the question.
    @Test func theSameWordsThatDayDontAskAgain() async throws {
        let (store, server) = await store([Promised(kind: "meet_up")])
        store.sheet = .card(.new([Self.mom], text: "Ring about the trip"))
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            // The card's own reads (Coming up, and when to remind you) go first, so neither takes the save's answer.
            #expect(await eventually { server.requests.count { $0.method == .get && $0.path != "/v1/today" } == 2 })
            server.then(Self.made)
            try await helpers.press("Promise it", in: view)
            #expect(await eventually { store.sheet == nil })
        }
        #expect(server.changes.count == 1)
    }

    // "Also promise to call Mom?" after a new reminder: the question first, and closed, the reminder's is still there.
    // Break: the reminder's question gone with nothing promised.
    @Test func theQuestionAfterAReminderAsksFirstAndStays() async throws {
        let (store, server) = await store([Promised()])
        store.askToPromise(
            ReminderItem(
                id: "r1", friendId: "mom", what: "Call Mom", details: "", happensOn: nil, day: "2026-12-30", pings: []),
            friend: Self.momItem)
        let question = try #require(store.question)
        store.promiseAskedOrAsk(question, on: "2026-12-30")
        guard case .alreadyPromised(let asked, _) = store.sheet else {
            Issue.record("it should ask first")
            return
        }
        #expect(asked.title == "You already promised to call Mom today.")
        store.sheet = nil
        #expect(store.question?.id == question.id)
        #expect(server.changes.isEmpty)
    }

    private static func call(on day: String) -> PromiseItem {
        PromiseItem(
            id: "call-\(day)", text: "Call Mom", details: "", countsAs: .call, day: day, time: nil, place: nil,
            keptYourWord: true, state: "open", friends: [mom])
    }
    private static let mom = PromiseItem.Friend(id: "mom", shortName: "Mom", contactId: nil, state: "open")
    private static let momItem = FriendItem(
        id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: nil,
        birthday: nil, pips: 0, onBreak: nil, status: "")
}

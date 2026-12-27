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

    // The spec's words. Break: a late or a later promise said without its day, or two friends' names run together.
    @Test(arguments: [
        ("call", "2026-12-30", ["mom"], "You already promised to call Mom today."),
        ("call", "2026-12-31", ["mom"], "You already promised to call Mom tomorrow."),
        ("text", "2026-12-25", ["mom"], "You already promised to text Mom on Fri."),
        ("meet_up", "2026-12-31", ["mom", "leo"], "You already promised to meet up with Mom & Leo tomorrow."),
    ]) func itSaysWhatYouAlreadyPromised(
        _ kind: String, _ day: String, _ friends: [String], _ words: String
    ) async throws {
        let (store, _) = await store([
            Promised(kind: kind, day: day, late: day < "2026-12-30" ? 5 : nil, friends: friends)
        ])
        let new = try #require(CountsAs(rawValue: kind))
        #expect(store.alreadyPromised(new, with: friends, on: "2026-12-30")?.title == words)
    }

    // "One of that kind open", for a friend the new one is for. Break: a text asked about as the call, or Leo's promise
    // for Mom's.
    @Test func anotherKindOrFriendNeverAsks() async {
        let (store, _) = await store([Promised()])
        #expect(store.alreadyPromised(.text, with: ["mom"], on: "2026-12-30") == nil)
        #expect(store.alreadyPromised(.call, with: ["leo"], on: "2026-12-30") == nil)
        #expect(store.alreadyPromised(.call, with: ["leo", "mom"], on: "2026-12-30")?.friends.map(\.id) == ["mom"])
    }

    // Several: the one on the new promise's day, else the soonest, with Coming up's after this week. Break: whichever
    // comes first, or a promise three weeks away never asked about.
    @Test func theOneThatDayElseTheSoonest() async {
        let (store, _) = await store([Promised(id: "tomorrow", day: "2026-12-31"), Promised(id: "today")])
        let later = PromiseItem(
            id: "later", text: "Call Mom", details: "", countsAs: .call, day: "2027-01-20", time: nil, place: nil,
            keptYourWord: true, state: "open", friends: [Self.mom])
        store.comingUpPromises = { [later] }
        func asked(_ day: String) -> String? { store.alreadyPromised(.call, with: ["mom"], on: day)?.promise.id }
        #expect(asked("2026-12-31") == "tomorrow")
        #expect(asked("2027-01-05") == "today")
        #expect(asked("2027-01-20") == "later")
        let (empty, _) = await self.store([])
        empty.comingUpPromises = { [later] }
        #expect(
            empty.alreadyPromised(.call, with: ["mom"], on: "2026-12-30")?.title
                == "You already promised to call Mom on Wed Jan 20.")
    }

    // "Change that one opens it, and nothing new is made", from a nudge's one-tap Promise. Break: the second promise
    // made before you answer, or as well as the card opening.
    @Test func changeThatOneOpensItAndMakesNothing() async throws {
        let (store, server) = await store(
            [Promised(day: "2026-12-31")], nudge: WasThatItTests.nudge("just_in_time"))
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise", in: view)
            _ = try await VoiceOver.find("You already promised to call Mom tomorrow.", in: view)
            try await helpers.press("Change that one", in: view)
            #expect(await eventually { if case .card(.edit) = store.sheet { true } else { false } })
        }
        guard case .card(.edit(let promise)) = store.sheet else { return }
        #expect(promise.id == "call")
        #expect(server.changes.isEmpty)
    }

    // Break: Make another only closing the question.
    @Test func makeAnotherMakesIt() async throws {
        let (store, server) = await store(
            [Promised(day: "2026-12-31")], nudge: WasThatItTests.nudge("just_in_time"))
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
        let (store, server) = await store([Promised(kind: "meet_up", day: "2026-12-31")])
        store.sheet = .card(.new([Self.mom], text: "Dinner"))
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            try await helpers.press("Promise it", in: view)
            _ = try await VoiceOver.find("You already promised to meet up with Mom tomorrow.", in: view)
            try await helpers.press("Back to Dinner", in: view)
            _ = try await VoiceOver.find("Promise it", in: view)
            #expect(server.changes.isEmpty)
            try await helpers.press("Promise it", in: view)
            server.then(Self.made)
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
        let (store, server) = await store([Promised(day: "2026-12-31")])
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
        #expect(asked.title == "You already promised to call Mom tomorrow.")
        store.sheet = nil
        #expect(store.question?.id == question.id)
        #expect(server.changes.isEmpty)
    }

    private static let mom = PromiseItem.Friend(id: "mom", shortName: "Mom", contactId: nil, state: "open")
    private static let momItem = FriendItem(
        id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: nil,
        birthday: nil, pips: 0, onBreak: nil, status: "")
}

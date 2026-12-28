import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// "Count this as catching up with Mom?" after a tick (specs/012-reminders, "Does it count?"; specs/008-stars-streak,
/// "Reminders and things that repeat"). Which kind the words are is `PromiseAskTests`.
@MainActor struct CountAskTests {
    private static let mom = FriendItem(
        id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: 7,
        birthday: nil, pips: 0, onBreak: nil, status: "")

    private static func call(friendId: String?) -> String {
        let friend = friendId.map { #""\#($0)""# } ?? "null"
        return #"{"id":"r1","friendId":\#(friend),"what":"Call Mom","details":"","happensOn":null,"day":"2027-01-03","#
            + #""pings":[],"promiseId":null,"on":true,"done":false,"daysLate":null,"#
            + #""repeat":{"words":"Every Sun","regularId":"g1"}}"#
    }

    private static func today(friendId: String? = "mom") -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2027-01-03","name":"Sun","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"reminders":[\#(call(friendId: friendId))]}"#)
    }

    private static let ticked = FakeServer.Answer.json(.ok, call(friendId: "mom"))

    private static func counted(stars: Int, because: String = "null") -> FakeServer.Answer {
        .json(
            .created,
            #"{"bubble":{"id":"b1","kind":"caught_up","nudgeType":null,"text":"Caught up","details":"","#
                + #""countsAs":"call","stars":\#(stars),"day":"2027-01-03","time":null,"state":"done","#
                + #""label":"We caught up","line":null,"place":null,"firstDay":null,"keptYourWord":false,"#
                + #""bonusStars":0,"makesUpForBubbleId":null,"friends":[]},"#
                + #""stars":{"kind":\#(stars),"keptYourWord":0,"noneBecause":\#(because)},"starTotal":360,"#
                + #""changeId":"c1","rhythmRenewed":[],"stillWant":null}"#)
    }

    private func asking(_ store: TodayStore) -> CountAsk? {
        guard case .count(let asked)? = store.sheet else { return nil }
        return asked
    }

    // The tick is saved first, so closing the question is a No. Break: the tick waiting for an answer, or the catch-up
    // counted before you say so.
    @Test func aTickAsksOnceItIsSaved() async throws {
        let (store, server) = await StopRepeatingTests.store(Self.today(), then: [Self.ticked, Self.today()])
        await store.markDone(try #require(store.board?.reminders.first))
        #expect(asking(store)?.reminder.what == "Call Mom")
        #expect(asking(store)?.often == "Every Sunday")
        #expect(server.changes.map { $0.prefix(27) } == ["POST /v1/reminders/r1/done "])
    }

    // Break: "Take vitamins" asking whether you caught up with nobody.
    @Test func oneForYouAsksNothing() async throws {
        let (store, _) = await StopRepeatingTests.store(
            Self.today(friendId: nil), then: [Self.ticked, Self.today(friendId: nil)])
        await store.markDone(try #require(store.board?.reminders.first))
        #expect(store.sheet == nil)
    }

    // Break: a tick that wasn't saved asking all the same, or an untick asking.
    @Test func onlyATickThatSavedAsks() async throws {
        let (store, _) = await StopRepeatingTests.store(
            Self.today(), then: [.json(.notFound, #"{"error":"not_found"}"#), Self.today(), Self.ticked, Self.today()])
        let row = try #require(store.board?.reminders.first)
        await store.markDone(row)
        #expect(store.sheet == nil)
        await store.notDone(row)
        #expect(store.sheet == nil)
    }

    // The tick saves slowly and you've gone somewhere else. Break: the question over a friend's page, another tab or
    // Settings, about a reminder no longer in sight.
    @Test(arguments: ["page", "tab", "covered"]) func itNeverOpensOverSomethingElse(_ gone: String) async throws {
        let held = FakeServer.Held(Self.ticked)
        let (store, server) = await StopRepeatingTests.store(Self.today(), then: [.held(held)])
        server.today = Self.today()
        let row = try #require(store.board?.reminders.first)
        async let tick: Void = store.markDone(row)
        await held.sent()
        switch gone {
        case "page": store.friendPage = "leo"
        case "tab": store.tab = .notes
        default: store.covered = true
        }
        held.release()
        await tick
        #expect(store.sheet == nil)
    }

    // The tray covers Today, and closing it isn't going somewhere else. Break: a tick in the tray never asking.
    @Test func aTickInTheTrayAsksWithTheTrayOpenOrClosed() async throws {
        for stays in [true, false] {
            let held = FakeServer.Held(Self.ticked)
            let (store, server) = await StopRepeatingTests.store(Self.today(), then: [.held(held)])
            server.today = Self.today()
            store.covered = true
            let row = try #require(store.board?.reminders.first)
            async let tick: Void = store.markDone(row)
            await held.sent()
            store.covered = stays
            held.release()
            await tick
            #expect(asking(store) != nil)
        }
    }

    // A call is 20 stars, never with Kept your word. Break: the catch-up on another friend or kind, or a promise's
    // bonus in the pill.
    @Test func aYesIsACatchUpOfThatKind() async throws {
        let (store, server) = await StopRepeatingTests.store(
            Self.today(), then: [Self.counted(stars: 20), Self.today()])
        let asked = CountAsk(reminder: try #require(store.board?.reminders.first))
        await store.countCatchUp(asked, with: Self.mom, as: .call)
        #expect(
            server.changes == [#"POST /v1/friends/mom/caught-up {"countsAs":"call","id":"\#(asked.id)"}"#])
        #expect(store.pill?.kind == .done(.call, "Mom", stars: 20, keptYourWord: 0))
        #expect(store.pill?.undo != nil)
    }

    // Each friend's stars count once a day. Break: a yes that says nothing about the stars the tray showed not coming.
    @Test func aSecondOneTheSameDaySaysWhyThereAreNoStars() async throws {
        let (store, _) = await StopRepeatingTests.store(
            Self.today(), then: [Self.counted(stars: 0, because: #""friend_today""#), Self.today()])
        let asked = CountAsk(reminder: try #require(store.board?.reminders.first))
        await store.countCatchUp(asked, with: Self.mom, as: .call)
        #expect(
            store.pill?.kind
                == .done(.call, "Mom", stars: 0, keptYourWord: 0, noStars: "Already got stars for Mom today"))
    }

    // Break: a dropped connection counting one call twice.
    @Test func aResendIsTheSameCatchUp() async throws {
        let (store, server) = await StopRepeatingTests.store(
            Self.today(), then: [.offline, Self.counted(stars: 20), Self.today()])
        let asked = CountAsk(reminder: try #require(store.board?.reminders.first))
        await store.countCatchUp(asked, with: Self.mom, as: .call)
        #expect(server.changes.count == 2)
        #expect(server.changes.allSatisfy { $0.contains(asked.id) })
    }
}

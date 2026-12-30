import Foundation
import HTTPTypes
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Answering on Today (specs/005-promises, steps 9 and 13): what's sent, the pill and its 6 s, and a save that can't
/// get through being tried twice more, then undone on screen with "Couldn't save · Try again".
@MainActor struct TodayStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let clock = ManualClock()

    /// Today with these promises (Basketball with Sam, meet up, each); Basketball alone unless said.
    private static func today(_ ids: [String] = ["p1"], streak: String = "null") -> FakeServer.Answer {
        let promises = ids.map { id in
            #"""
            {"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up",
             "sentence":"Basketball with Sam","shortSentence":"Basketball with Sam","stars":80,"day":"2026-12-08","time":null,"state":"open","label":"Promise","line":null,"place":null,
             "firstDay":"2026-12-08","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,
             "friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"friend":null}
            """#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":[\#(promises.joined(separator: ","))],"#
                + #""friends":[],"done":0,"total":1}],"streak":\#(streak)}"#)
    }

    private static let kept = FakeServer.Answer.json(
        .ok,
        #"{"bubble":{"id":"p1","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
            + #""stars":80,"day":"2026-12-08","time":null,"state":"done","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-08","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]},"#
            + #""stars":{"kind":80,"keptYourWord":40},"starTotal":120,"changeId":"change-1","#
            + #""rhythmRenewed":[],"stillWant":null}"#)

    /// A store showing Today with Basketball on it, then answering with `answers`.
    private func store(then answers: [FakeServer.Answer]) async -> (TodayStore, FakeServer) {
        let transport = FakeServer([Self.today()] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        return (store, transport)
    }

    private func basketball(_ store: TodayStore) throws -> PromiseItem {
        try #require(store.board?.days.first?.open.first?.promise)
    }

    /// The JSON of each request sent to `path`.
    private func sent(_ transport: FakeServer, to path: String) -> [[String: AnyHashable]] {
        zip(transport.requests, transport.bodies).compactMap { request, body in
            guard request.path == path, let data = body.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: AnyHashable]
        }
    }

    // A server one change ahead of this build sends fields the app doesn't know yet: on Today, on a bubble and on a
    // friend. The app reads what it knows and skips the rest (apps/api/src/app.ts, openObjects). Break: the generated
    // client refusing the whole answer, so Today shows an error until the phone is updated.
    @Test func todayLoadsWhenTheServerSendsFieldsTheAppDoesntKnow() async throws {
        let bubble = #"""
            {"id":"p1","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up",
             "stars":80,"day":"2026-12-08","time":null,"state":"open","label":"Promise","line":null,"place":null,
             "firstDay":"2026-12-08","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"newOnBubble":1,
             "friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null,"newOnFriend":"x"}],"friend":null}
            """#
        let today = FakeServer.Answer.json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"newOnToday":{"a":[1]},"days":[{"date":"2026-12-08","#
                + #""name":"Tue","bubbles":[\#(bubble)],"friends":[],"done":0,"total":1}]}"#)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: FakeServer([today]), accessToken: { realToken }),
            clock: clock, retryPause: .seconds(1))
        await store.load()
        #expect(try basketball(store).text == "Basketball")
    }

    // Spec F4 6: a pill under the strip goes after 6 s (NudgeMotion.undoWindow), and a newer pill isn't cut short by
    // an older one's time. Break: a pill that stays, leaves early, or takes the next one with it.
    @Test func aPillGoesAfterSixSeconds() async {
        let (store, _) = await store(then: [])
        store.show(.note("Called off", detail: nil))
        await clock.waitForSleepers()
        clock.advance(by: .milliseconds(5900))
        await settle()
        #expect(store.pill?.kind == .note("Called off", detail: nil))
        store.show(.note("Moved to Sat", detail: nil))
        await clock.waitForSleepers(2)
        clock.advance(by: .milliseconds(100))
        await settle()
        #expect(store.pill?.kind == .note("Moved to Sat", detail: nil))
        clock.advance(by: .seconds(6))
        #expect(await eventually { store.pill == nil })
    }

    // Spec F4 6 and F7's done pill: "Met up with Sam ★ +80", the bonus +40, Undo with the change's id, gone after 6 s.
    // Break: the pill staying up, leaving early, or losing the stars or the change Undo needs.
    @Test func keepingShowsTheDonePillForSixSeconds() async throws {
        let (store, _) = await store(then: [Self.kept, Self.today([])])
        await store.keep(try basketball(store))

        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 40))
        #expect(store.pill?.undo == TodayStore.Undo(bubbleId: "p1", changeId: "change-1", stars: 120))
        #expect(store.board?.days.first?.open.isEmpty == true)
        await clock.waitForSleepers()
        clock.advance(by: .milliseconds(5900))
        await settle()
        #expect(store.pill != nil)
        clock.advance(by: .milliseconds(100))
        #expect(await eventually { store.pill == nil })
    }

    // Tim, 2026-12-16: the done pill belongs under Today's strip, where the bubble was done, even when the server
    // answers after you've gone to Coming up; a card's pill raised on Coming up shows there, not on Friends. Break: a
    // pill taking whichever tab is showing when the answer lands, so the done pill shows over Coming up.
    @Test func aDoneAnsweredAfterLeavingTodayStaysOnToday() async throws {
        let held = FakeServer.Held(Self.kept)
        let (store, _) = await store(then: [.held(held), Self.today([])])
        let promise = try basketball(store)
        let keeping = Task { await store.keep(promise) }
        await held.sent()
        store.tab = .comingUp
        held.release()
        await keeping.value

        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 40))
        #expect(store.pill?.tab == .today)
        store.show(.note("Deleted", detail: nil))
        #expect(store.pill?.tab == .comingUp)
    }

    // A save that can't get through says so on the tab you're on, wherever it started, so Try again is in sight (from
    // the Claude review of #517). Break: "Couldn't save · Try again" kept on Coming up, unseen once you're on Today.
    @Test func aSaveThatFailsSaysSoOnTheTabShowing() async throws {
        let (store, _) = await store(then: [.offline, .offline, .offline])
        let promise = try basketball(store)
        store.tab = .comingUp
        let keeping = Task { await store.keep(promise, ticked: "n1") }
        await clock.waitForSleepers()
        store.tab = .today
        clock.advance(by: .seconds(1))
        await clock.waitForSleepers()
        clock.advance(by: .seconds(1))
        await keeping.value

        #expect(store.pill?.kind == .couldntSave)
        #expect(store.pill?.tab == .today)
    }

    // Spec F3 "An action that can't be saved" and plan step 13: tried twice more quietly, then the bubble comes back
    // and the pill says "Couldn't save · Try again"; Try again sends the same action id, so the server can't count it
    // twice. Break: no retries, a board left without the bubble, or a new id on Try again.
    @Test func aSaveThatCantGetThroughPutsTheBoardBack() async throws {
        let (store, transport) = await store(then: [.offline, .json(.serviceUnavailable, "{}"), .offline])
        let promise = try basketball(store)
        let keeping = Task { await store.keep(promise, ticked: "n1") }
        // The quiet retries wait a second each.
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await keeping.value

        #expect(store.board?.days.first?.open.map(\.id) == ["p1"])
        #expect(store.pill?.kind == .couldntSave)

        transport.answers = [Self.kept, Self.today([])]
        await store.tryAgain()
        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 40))
        #expect(store.board?.days.first?.open.isEmpty == true)
        let ids = Set(sent(transport, to: "/v1/bubbles/p1/done").map { $0["actionId"] as? String })
        #expect(ids.count == 1)
    }

    // Two answers at once: the one that can't get through comes back alone; the other, saved, stays gone. Break: a
    // failed save putting the whole board back as it was when it started, so the saved one shows again.
    @Test func aFailedSaveBringsBackOnlyItsOwnBubble() async throws {
        let transport = FakeServer([Self.today(["p1", "p2"])])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        let open = try #require(store.board?.days.first).open.compactMap(\.promise)
        // p1 can't get through: its first try finds no one, and it waits to try again.
        transport.answers = [.offline]
        let first = Task { await store.keep(open[0], ticked: "n1") }
        await clock.waitForSleepers()
        // Meanwhile p2 is kept, and Today (read again) has only p1 left.
        transport.answers = [Self.kept, Self.today(["p1"])]
        await store.keep(open[1])
        transport.answers = [.offline, .offline]
        for _ in 0..<2 {
            await clock.waitForSleepers(2)
            clock.advance(by: .seconds(1))
        }
        await first.value
        #expect(store.board?.days.first?.open.map(\.id) == ["p1"])
        #expect(store.pill?.kind == .couldntSave)
    }

    // Two misses and then an answer is a save like any other. Break: giving up after the first miss.
    @Test func aSaveThatGetsThroughOnARetryIsQuiet() async throws {
        let (store, _) = await store(then: [.offline, .offline, Self.kept, Self.today([])])
        let promise = try basketball(store)
        let keeping = Task { await store.keep(promise) }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await keeping.value
        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 40))
    }

    // The header's stars move with the done pill (the answer's starTotal), and Undo takes them back at once; a keep
    // that can't be saved puts them back too. Break: the chip staying at 0 after "Met up with Sam ★ +80", or keeping
    // stars that Undo or a failed save took back.
    @Test func theStarsMoveWithTheDonePillAndBackOnUndo() async throws {
        let (store, transport) = await store(then: [Self.kept, Self.today([])])
        let promise = try basketball(store)
        await store.keep(promise)
        #expect(store.starTotal == 120)
        // The pill's own Undo, which carries what the keep earned.
        let undo = try #require(store.pill?.undo)
        transport.answers = [.offline, .offline, .offline]
        let undoing = Task { await store.undo(undo) }
        for _ in 0..<2 {
            await clock.waitForSleepers(2)
            clock.advance(by: .seconds(1))
        }
        await undoing.value
        // Couldn't be undone: the stars are back, and Try again takes them off once it's saved.
        #expect(store.starTotal == 120)
        transport.answers = [.json(.ok, Self.bubbleJSON), Self.today()]
        await store.tryAgain()
        #expect(store.starTotal == 0)
        // The done pill's 6 s run out first, so the only sleeps left are the retries'.
        clock.advance(by: .seconds(6))
        transport.answers = [.offline, .offline, .offline]
        // One that answers a nudge too still waits for Try again.
        let keeping = Task { await store.keep(promise, ticked: "n1") }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await keeping.value
        #expect(store.starTotal == 0)
    }

    // The done moment (spec F3 and F7): keeping Basketball plays it with the 80 stars the bubble shows, and when the
    // keep earns Kept your word, its +40 plays as a second beat. Break: no burst or flying stars on a keep, or Kept
    // your word's gold beat never playing (or playing when it wasn't earned).
    @Test func aKeepPlaysTheDoneMomentThenKeptYourWord() async throws {
        guard case .json(let status, let body) = Self.kept else { throw CancellationError() }
        let noBonus = FakeServer.Answer.json(
            status, body.replacingOccurrences(of: #""keptYourWord":40"#, with: #""keptYourWord":0"#))
        let (store, _) = await store(then: [noBonus, Self.today(), Self.kept, Self.today([])])
        let promise = try basketball(store)
        await store.keep(promise)
        #expect(store.moment?.kind == .done(stars: 80))
        await store.keep(promise)
        #expect(store.moment?.kind == .keptYourWord(40))
    }

    /// Breaks if the all-clear moment can play for a board read again with nothing left (another phone answered it, a
    /// new day), or not for the answer here that took the last bubble off Today (spec F3).
    @Test func onlyAnAnswerHereClearsToday() async throws {
        let (reloaded, _) = await store(then: [Self.today([])])
        await reloaded.load()
        #expect(reloaded.board?.days.first?.open.isEmpty == true)
        #expect(reloaded.clears == 0)
        let (answered, _) = await store(then: [Self.kept, Self.today([])])
        await answered.keep(try basketball(answered))
        #expect(answered.clears == 1)
    }

    /// Spec 004, step 4: "It plays when the last bubble that counts is done", and Nudge's optional one floats on. Break:
    /// the moment held back by a bubble nobody has to do, or played by an optional one with a promise still open.
    @Test func anOptionalBubbleDoesntHoldTheAllClearBack() async throws {
        let song = #"""
            {"id":"song","kind":"nudge","nudgeType":"just_in_time","text":"Send a song","details":"","countsAs":"text",
             "stars":10,"day":"2026-12-08","time":null,"state":"open","label":"Nudge · today only","line":null,"place":null,
             "firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"writtenBy":"nudge",
             "friends":[{"id":"mom","shortName":"Mom","state":"open","doneOn":null}],"friend":null}
            """#
        guard case .json(let status, let body) = Self.today() else { throw CancellationError() }
        let both = FakeServer.Answer.json(
            status, body.replacingOccurrences(of: #""bubbles":["#, with: #""bubbles":[\#(song),"#))
        func opened() async -> TodayStore {
            let store = TodayStore(
                api: APIClient.make(
                    config: config, transport: FakeServer([both, Self.kept, Self.today([])]),
                    accessToken: { realToken }), clock: clock, retryPause: .seconds(1))
            await store.load()
            return store
        }
        let promiseFirst = await opened()
        let promise = try #require(promiseFirst.board?.days.first?.open.first { $0.id == "p1" }?.promise)
        await promiseFirst.keep(promise)
        #expect(promiseFirst.clears == 1)

        let songFirst = await opened()
        await songFirst.save("done", hiding: "song", { .saved(()) }, then: { _ in })
        #expect(songFirst.clears == 0)
    }

    /// The all-clear moment waits for every answer still on its way when Today is cleared, since any of them can bring
    /// Kept your word, which plays first (spec F3). Break: the moment free to start once the last bubble's own answer
    /// is in while an earlier keep's is still coming, or held back for good after them.
    @Test func theAllClearWaitsForEveryAnswerOnItsWay() async throws {
        let transport = FakeServer([Self.today(["p1", "p2"])])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        let open = try #require(store.board?.days.first).open.compactMap(\.promise)
        // p1's first try finds no one, and it waits to try again.
        transport.answers = [.offline]
        let first = Task { await store.keep(open[0]) }
        await clock.waitForSleepers()
        // Meanwhile p2, the last one on Today, is kept and saved.
        transport.answers = [Self.kept, Self.today(["p1"])]
        await store.keep(open[1])
        #expect(store.clears == 1)
        #expect(store.clearing)
        // p1 gets through, with Kept your word: only now may the all-clear start.
        transport.answers = [Self.kept, Self.today([])]
        clock.advance(by: .seconds(1))
        await first.value
        #expect(!store.clearing)
        #expect(store.moment?.kind == .keptYourWord(40))
    }

    /// What an answer does to the flame is known once Today has been read after it. Break: "You saved your flame" coming
    /// after the all-clear moment, or that read failing and the moment held back for good.
    @Test func theFlameWaitsForTheReadAfterAnAnswer() async throws {
        let kept = FakeServer.Held(Self.kept)
        let read = FakeServer.Held(.offline)
        let transport = FakeServer([Self.today(["p1"]), .held(kept), .held(read)])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock)
        await store.load()
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        #expect(!store.settling)
        let answer = Task { await store.keep(promise) }
        await kept.sent()
        #expect(store.settling)
        kept.release()
        await read.sent()
        #expect(store.settling && !store.clearing)
        read.release()
        await answer.value
        #expect(!store.settling)
    }

    /// The same for a keep that leaves the bubble on Today: "I went anyway" for Sam is still on its way when Priya's
    /// part, the last thing left, is kept (from CodeRabbit). Break: only answers that took a bubble off Today counted.
    @Test func theAllClearWaitsForAWentAnywayOnItsWay() async throws {
        let sam = #"{"id":"sam","shortName":"Sam","state":"open","doneOn":null}"#
        guard case .json(let status, let body) = Self.today() else { throw CancellationError() }
        let transport = FakeServer([
            .json(
                status,
                body.replacingOccurrences(
                    of: sam, with: sam + #",{"id":"priya","shortName":"Priya","state":"open","doneOn":null}"#))
        ])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }), clock: clock,
            retryPause: .seconds(1))
        await store.load()
        let basketball = try basketball(store)
        // Sam's part finds no one at first, and waits to try again; the bubble stays for Priya.
        transport.answers = [.offline]
        let went = Task { await store.keep(basketball, friendIds: ["sam"]) }
        await clock.waitForSleepers()
        transport.answers = [Self.kept, Self.today([])]
        await store.keep(basketball)
        #expect(store.clears == 1)
        #expect(store.clearing)
        transport.answers = [Self.kept, Self.today([])]
        clock.advance(by: .seconds(1))
        await went.value
        #expect(!store.clearing)
    }

    // Spec "The API", call-off: on its day only with countsAsBroken (the midnight guard); before it, without; the pill
    // shows the server's line. Break: a free call-off sent at 11:59 PM breaking the promise, or "I can't make it"
    // refused with would_break.
    @Test func callingOffOnItsDaySaysItCountsAsBroken() async throws {
        let calledOff = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubbleJSON),"changeId":"change-2"}"#)
        let (store, transport) = await store(then: [calledOff, Self.today([]), calledOff, Self.today()])
        let promise = try basketball(store)
        #expect(await store.callOff(promise, onItsDay: true))
        #expect(store.pill?.kind == .note("Called off", detail: "Basketball with Sam"))
        // Saved, so "Still want to?" opens (also when it's saved on a later Try again).
        #expect(store.sheet?.id == "still-p1")
        #expect(store.pill?.undo == TodayStore.Undo(bubbleId: "p1", changeId: "change-2"))
        await store.callOff(promise, onItsDay: false)
        #expect(sent(transport, to: "/v1/bubbles/p1/call-off").map { $0["countsAsBroken"] as? Bool } == [true, nil])
    }

    // Agreed 2026-12-26: calling it off on its day with a 22-day flame says the flame is out, and so does "Still want
    // to?"; before its day it's free. Break: the flame going out unsaid, or a free call-off said to cost it.
    @Test func callingOffWithAFlameSaysItsOut() async throws {
        let calledOff = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubbleJSON),"changeId":"change-2"}"#)
        let flame = Self.today(
            streak: #"{"days":22,"flame":"going","late":[],"state":"going","monthRing":false,"wentUp":null}"#)
        let (store, _) = await store(then: [flame, calledOff, flame, calledOff, flame])
        await store.load()
        let promise = try basketball(store)
        #expect(store.board?.flameAtStake(promise) == true)
        #expect(await store.callOff(promise, onItsDay: true))
        #expect(store.pill?.kind == .note("Let go · your flame is out", detail: "Basketball with Sam"))
        guard case .stillWant(_, flameOut: true) = store.sheet else {
            Issue.record("Should say it is out")
            return
        }
        store.sheet = nil
        #expect(await store.callOff(promise, onItsDay: false))
        #expect(store.pill?.kind == .note("Called off", detail: "Basketball with Sam"))
        guard case .stillWant(_, flameOut: false) = store.sheet else {
            Issue.record("It was free")
            return
        }
    }

    // The phone still had it before its day (3 AM went by), so the server says no. Break: a flame said to go out when
    // there's none.
    @Test(arguments: [(22, "puts out your flame"), (0, "counts as a miss")])
    func aFreeCallOffRefusedOnItsDaySaysWhatItCosts(flame: Int, cost: String) async throws {
        let board = Self.today(
            streak: #"{"days":\#(flame),"flame":"going","late":[],"state":"going","monthRing":false,"wentUp":null}"#)
        let (store, _) = await store(then: [board, .json(.conflict, #"{"error":"would_break"}"#), board])
        await store.load()
        #expect(await store.callOff(try basketball(store), onItsDay: false) == false)
        #expect(
            store.pill?.kind
                == .note("Couldn't save that", detail: "It's today, so calling it off \(cost).", sentence: true))
    }

    // specs/008-stars-streak: a late promise is a missed one, and letting go of it puts the flame out, so calling it off
    // asks first, as on its day. Break: yesterday's promise called off at once, taking the flame with it.
    @Test func callingOffALatePromiseAsksFirst() async throws {
        let (store, transport) = await store(then: [])
        store.startCallOff(try basketball(store), today: "2026-12-09")
        #expect(store.sheet?.id == "cant-p1")
        #expect(sent(transport, to: "/v1/bubbles/p1/call-off").isEmpty)
    }

    // openapi.json: once its day has passed, call-off and friend-cancelled answer 409; letting go is /let-go, and a
    // friend's cancelling is the check-in's `cancelled`. Break: a late promise neither answer gets rid of.
    @Test func aLatePromiseIsLetGoAndACancelledOneIsTheCheckInsAnswer() async throws {
        let letGo = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubbleJSON),"changeId":"change-3"}"#)
        let cancelled = FakeServer.Answer.json(
            .ok,
            #"""
            {"changeId":"c1","row":{"bubbleId":"p1","friendId":"sam","day":"2026-12-07","answer":"cancelled",
             "after":null,"doneOn":null,"newDay":null},
             "stars":{"kind":0,"keptYourWord":0,"noneBecause":null,"weekFull":false},
             "starsNow":{"total":340,"week":240},"closed":[],"dayAnswered":true,"standing":"quiet"}
            """#)
        let (store, transport) = await store(then: [letGo, Self.today([]), cancelled, Self.today([])])
        let today = try basketball(store)
        let late = PromiseItem(
            id: today.id, text: today.text, details: "", countsAs: today.countsAs, day: "2026-12-07", time: nil,
            place: nil, keptYourWord: false, state: "open", friends: today.friends)
        #expect(await store.callOff(late, onItsDay: true))
        #expect(store.pill?.undo == TodayStore.Undo(bubbleId: "p1", changeId: "change-3"))
        #expect(sent(transport, to: "/v1/bubbles/p1/let-go").count == 1)
        #expect(await store.friendCancelled(late, friend: try #require(today.friends.first)))
        let answer = try #require(sent(transport, to: "/v1/check-in/answers").first)
        #expect(answer["answer"] as? String == "cancelled")
        #expect(answer["day"] as? String == "2026-12-07")
        #expect(answer["friendId"] as? String == "sam")
    }

    // specs/012-reminders, spec 8: Make it a reminder instead sends the promise to make-reminder with an action id (a
    // resend makes one reminder), the promise leaves Today, and the pill names the reminder. Break: the answer misread
    // as a refusal, so the pill says Couldn't save though the promise is now a reminder.
    @Test func makeItAReminderInsteadLeavesTodayAndSaysSo() async throws {
        let reminder =
            #"{"id":"r1","friendId":"sam","what":"Basketball","details":"","happensOn":"2026-12-08","day":"2026-12-08","#
            + #""pings":[{"day":"2026-12-08","time":"09:00","sent":false}],"promiseId":null,"on":true,"done":false}"#
        let made = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubbleJSON),"reminder":\#(reminder)}"#)
        let (store, transport) = await store(then: [made, Self.today([])])
        await store.makeReminderInstead(try basketball(store))
        #expect(store.board?.days.first?.open.isEmpty == true)
        #expect(store.pill?.kind == .note("Now a reminder", detail: "Basketball"))
        let sent = try #require(sent(transport, to: "/v1/bubbles/p1/make-reminder").first)
        #expect(UUID(uuidString: sent["actionId"] as? String ?? "") != nil)
    }

    // Spec "The API": "Sam cancelled" names Sam; Pick a new day sends the app's id for the new promise and the day.
    // Break: the wrong friend's part answered, a new promise sent without the app's id (a retry would make two), or iOS
    // asking to allow notifications for the cancelled one, or not for the new one (specs/012-reminders, decision 7).
    @Test func samCancelledThenANewDay() async throws {
        let (store, transport) = await store(then: [
            .json(.ok, Self.bubbleJSON), Self.today([]), .json(.created, Self.bubbleJSON), Self.today([]),
        ])
        let promise = try basketball(store)
        let sam = try #require(promise.friends.first)
        var asksForNotifications = false
        store.askToNotify = { asksForNotifications = true }
        #expect(await store.friendCancelled(promise, friend: sam))
        #expect(store.sheet?.id == "new-day-p1")
        #expect(!asksForNotifications)
        await store.newDay(promise, day: "2026-12-11")
        #expect(asksForNotifications)
        #expect(sent(transport, to: "/v1/bubbles/p1/friend-cancelled").first?["friendId"] as? String == "sam")
        let newDay = try #require(sent(transport, to: "/v1/bubbles/p1/new-day").first)
        #expect(newDay["day"] as? String == "2026-12-11")
        #expect(UUID(uuidString: newDay["id"] as? String ?? "") != nil)
        #expect(store.pill?.kind == .note("Promised for Fri, Dec 11", detail: "Basketball"))
    }

    // Spec F4 8 and 1: Delete before its day goes to Recently deleted; "Add Sam to it?" sends the promise's friends
    // with the new ones after them, at most 5. Break: deleting another promise, dropping a friend already on it,
    // sending more than the server's 5, or the promise's words in the pill's title, where long ones wrap.
    @Test func deleteAndAddToIt() async throws {
        let (store, transport) = await store(then: [
            .json(.noContent, ""), Self.today([]), .json(.ok, #"{"bubble":\#(Self.bubbleJSON)}"#), Self.today([]),
        ])
        let promise = try basketball(store)
        await store.delete(promise)
        #expect(
            transport.requests.contains { $0.method == .delete && $0.path?.hasPrefix("/v1/bubbles/p1?madeAt=") == true }
        )
        #expect(
            store.pill?.kind
                == .note("Deleted", detail: "In Settings → Recently deleted for 30 days", sentence: true))
        await store.add(["priya", "sam", "leo", "noah", "mom", "ben"], to: promise)
        let sent = try #require(sent(transport, to: "/v1/bubbles/p1").first)
        #expect(sent["friendIds"] as? [String] == ["sam", "priya", "leo", "noah", "mom"])
        #expect(store.pill?.kind == .note("Added to", detail: promise.text))
    }

    // Spec F4 5: "I went anyway" names Sam, so only his cancelled part is kept. Break: keeping every friend's part.
    @Test func wentAnywayNamesTheFriend() async throws {
        let (store, transport) = await store(then: [Self.kept, Self.today([])])
        await store.keep(try basketball(store), friendIds: ["sam"])
        #expect(sent(transport, to: "/v1/bubbles/p1/done").first?["friendIds"] as? [String] == ["sam"])
    }

    /// Only the friends it was done with light up on Today (spec 019). Breaks if keeping Sam's part lights Priya too, or
    /// keeping it for everyone leaves one out.
    @Test(arguments: [(["sam"], ["Sam"]), (nil, ["Sam", "Priya"])] as [([String]?, [String])])
    func whoItWasDoneWithLightsUp(friendIds: [String]?, lit: [String]) async throws {
        guard case .json(let status, let body) = Self.kept else { throw CancellationError() }
        let noBonus = FakeServer.Answer.json(
            status, body.replacingOccurrences(of: #""keptYourWord":40"#, with: #""keptYourWord":0"#))
        guard case .json(_, let alone) = Self.today() else { throw CancellationError() }
        let sam = #"{"id":"sam","shortName":"Sam","state":"open","doneOn":null}"#
        let withPriya = FakeServer.Answer.json(
            .ok,
            alone.replacingOccurrences(
                of: sam, with: sam + #",{"id":"priya","shortName":"Priya","state":"open","doneOn":null}"#))
        let (store, _) = await store(then: [withPriya, noBonus, Self.today([])])
        await store.load()
        await store.keep(try basketball(store), friendIds: friendIds)
        #expect(store.moment?.friends.map(\.shortName) == lit)
    }

    // Undo sends the change's id. Break: undoing by the bubble alone, which could take back a later change.
    @Test func undoSendsTheChange() async throws {
        let (store, transport) = await store(then: [.json(.ok, Self.bubbleJSON), Self.today()])
        await store.undo(TodayStore.Undo(bubbleId: "p1", changeId: "change-1", stars: 120))
        #expect(sent(transport, to: "/v1/bubbles/p1/undo").first?["changeId"] as? String == "change-1")
        #expect(store.board?.days.first?.open.map(\.id) == ["p1"])
    }

    private static let bubbleJSON =
        #"{"id":"p1","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
        + #""stars":80,"day":"2026-12-08","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
        + #""firstDay":"2026-12-08","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friends":[]}"#

    /// Gives what a clock tick woke 50 ms of real time to run, before checking that something didn't change.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
    }

}

/// Whether `condition` comes true within 5 s (real time), checked every millisecond.
@MainActor func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<5000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

/// Answers each request with the next answer in its list, or as if offline; remembers what it was sent.
final class FakeServer: ClientTransport, @unchecked Sendable {
    enum Answer {
        case json(HTTPResponse.Status, String)
        case offline
        /// An answer that waits until the test lets it go: a save still out.
        case held(Held)
    }

    /// An answer held back until `release()`.
    final class Held: @unchecked Sendable {
        let answer: Answer
        private let lock = NSLock()
        private var released = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var asked = false

        init(_ answer: Answer) { self.answer = answer }

        /// Waits, in real time (up to 5 s), until the request it answers has been sent.
        func sent() async {
            for _ in 0..<5000 where !lock.withLock({ asked }) { try? await Task.sleep(for: .milliseconds(1)) }
        }

        func release() {
            let waiting = lock.withLock {
                released = true
                defer { waiters = [] }
                return waiters
            }
            for waiter in waiting { waiter.resume() }
        }

        fileprivate func wait() async -> Answer {
            await withCheckedContinuation { (wake: CheckedContinuation<Void, Never>) in
                let now = lock.withLock {
                    asked = true
                    if released { return true }
                    waiters.append(wake)
                    return false
                }
                if now { wake.resume() }
            }
            return answer
        }
    }

    private let lock = NSLock()
    private var queued: [Answer]
    private var everyRead: Answer?
    private var ownAnswers: [String: Answer] = [:]
    private var sent: [(HTTPRequest, String)] = []

    /// Adds an answer once the test knows it (a card's ref is its chat item's id).
    func then(_ answer: Answer) { lock.withLock { queued.append(answer) } }

    /// The answer to the next request to `path`, which no other request can take: for a card that reads something of
    /// its own while the test saves.
    func then(_ answer: Answer, for path: String) { lock.withLock { ownAnswers[path] = answer } }

    init(_ answers: [Answer]) { self.queued = answers }

    var answers: [Answer] {
        get { lock.withLock { queued } }
        set { lock.withLock { queued = newValue } }
    }
    /// What every read of Today gets, once set: a read and a change sent together can't take each other's answer.
    var today: Answer? {
        get { lock.withLock { everyRead } }
        set { lock.withLock { everyRead = newValue } }
    }
    var requests: [HTTPRequest] { lock.withLock { sent.map(\.0) } }
    var bodies: [String] { lock.withLock { sent.map(\.1) } }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var text = ""
        if let body { text = try await String(collecting: body, upTo: 10_000) }
        var answer = lock.withLock {
            sent.append((request, text))
            if let everyRead, request.path == "/v1/today" { return everyRead }
            if let own = request.path.flatMap({ ownAnswers.removeValue(forKey: $0) }) { return own }
            return queued.isEmpty ? Answer.offline : queued.removeFirst()
        }
        if case .held(let held) = answer { answer = await held.wait() }
        guard case .json(let status, let json) = answer else { throw URLError(.notConnectedToInternet) }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

/// A clock that moves only when a test says so.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
    }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)
    private var sleepers: [(id: UUID, deadline: Instant, wake: CheckedContinuation<Void, any Error>)] = []

    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }

    /// Like a real clock's, a sleep whose task is cancelled ends at once with `CancellationError`, so it no longer
    /// counts as waiting.
    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                let ends: Result<Void, any Error>? = lock.withLock {
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if deadline <= current { return .success(()) }
                    sleepers.append((id, deadline, wake))
                    return nil
                }
                if let ends { wake.resume(with: ends) }
            }
        } onCancel: {
            let wake = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
                guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return sleepers.remove(at: index).wake
            }
            wake?.resume(throwing: CancellationError())
        }
    }

    /// Moves time on, waking every sleep that's due.
    func advance(by duration: Duration) {
        let due = lock.withLock {
            current = current.advanced(by: duration)
            let due = sleepers.filter { $0.deadline <= current }.map(\.wake)
            sleepers.removeAll { $0.deadline <= current }
            return due
        }
        for wake in due { wake.resume() }
    }

    /// Whether any sleep is waiting on this clock.
    var isSleptOn: Bool { lock.withLock { !sleepers.isEmpty } }

    /// Waits, in real time (up to 5 s), until `count` sleeps are waiting on this clock: a save reaches its sleep only
    /// after the fake server answered on another thread, which yielding alone doesn't wait for. With `dueWithin`,
    /// only sleeps due that soon count, so a longer one still waiting from earlier (a 6 s "Saved · Undo") doesn't
    /// stand in for the one about to start.
    func waitForSleepers(_ count: Int = 1, dueWithin: Duration? = nil) async {
        func waiting() -> Int {
            lock.withLock {
                guard let dueWithin else { return sleepers.count }
                let by = current.advanced(by: dueWithin)
                return sleepers.filter { $0.deadline <= by }.count
            }
        }
        for _ in 0..<5000 where waiting() < count {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
}

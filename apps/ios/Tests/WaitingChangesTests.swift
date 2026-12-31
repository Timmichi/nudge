import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// What you answer on Today with no connection (specs/020-offline, "Saving"): kept on the phone, sent later as they were
/// tapped, and taken back with Undo.
@MainActor struct WaitingChangesTests {
    private let clock = ManualClock()
    private let server = FakeServer([])
    private let defaults = UserDefaults(suiteName: "waiting-\(UUID().uuidString)")!

    /// Today with 100 stars and the promises and nudges named ("n…" is a nudge), 80 stars each.
    private static func today(_ ids: [String], total: Int = 100, faces: String = "") -> FakeServer.Answer {
        let bubbles = ids.map { id in
            let nudge = id.hasPrefix("n")
            return
                #"{"id":"\#(id)","kind":"\#(nudge ? "nudge" : "promise")","nudgeType":\#(nudge ? #""rhythm""# : "null"),"#
                + #""text":"Basketball","details":"","countsAs":"meet_up","stars":80,"day":"2026-12-08","time":null,"#
                + #""state":"open","label":"Promise","line":null,"place":null,"firstDay":"2026-12-08","#
                + #""keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
                + #""friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"friend":null}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":["#
                + bubbles.joined(separator: ",") + #"],"friends":[\#(faces)],"done":0,"total":2}],"#
                + #""stars":{"total":\#(total),"week":0,"weekLimit":400},"streak":null}"#)
    }

    private static func kept(_ id: String) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"bubble":\#(bubble(id)),"stars":{"kind":80,"keptYourWord":0},"starTotal":180,"#
                + #""changeId":"change-\#(id)","rhythmRenewed":[],"stillWant":null}"#)
    }

    private static func bubble(_ id: String) -> String {
        #"{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Basketball","details":"","countsAs":"meet_up","#
            + #""stars":80,"day":"2026-12-08","time":null,"state":"done","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-08","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[]}"#
    }

    private var api: Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
    }

    private static let nothingComingUp = #"{"days":[],"months":[],"noDayYet":[],"repeating":[]}"#

    /// The app opened: a store with this phone's list, and Today read.
    private func opened(_ waiting: UnsentList<WaitingChange>? = nil) async -> TodayStore {
        let store = TodayStore(
            api: api, clock: clock, retryPause: .zero,
            waiting: waiting ?? UnsentList(key: "changes-ana", defaults: defaults),
            refused: UnsentList(key: "refused-ana", defaults: defaults))
        await store.load()
        return store
    }

    private func item(_ store: TodayStore, _ id: String) throws -> TodayBoard.Item {
        try #require(store.board?.days.first?.open.first { $0.id == id })
    }

    private func open(_ store: TodayStore) -> [String]? { store.board?.days.first?.open.map(\.id) }

    private func sent(to path: String) -> [[String: AnyHashable]] {
        zip(server.requests, server.bodies).compactMap { request, body in
            guard request.path == path else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: AnyHashable]
        }
    }

    // Spec, "Saving": done with no connection, the bubble leaves, its stars show, and nothing asks to try again. After
    // a restart it goes out before Today is read, with the same id and the time of the tap, and counts once. Break: the
    // bubble coming back, the change lost with the app, a new id, or the time it was sent in place of the tap's.
    @Test func didItWithNoConnectionIsSentAfterARestart() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        let tapped = Date.now
        await store.keep(try #require(item(store, "p1").promise))
        #expect(open(store) == ["p2"])
        #expect(store.starTotal == 180)
        #expect(store.pill?.kind == .done(.meetUp, "Sam", stars: 80, keptYourWord: 0))
        try await Task.sleep(for: .milliseconds(1100))

        server.today = Self.today(["p2"], total: 180)
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        let again = await opened()
        #expect(open(again) == ["p2"])
        #expect(again.starTotal == 180)
        let tries = sent(to: "/v1/bubbles/p1/done")
        #expect(tries.count == 4)
        #expect(Set(tries.map { $0["actionId"] }).count == 1)
        #expect(Set(tries.map { $0["madeAt"] }).count == 1)
        let madeAt = try #require(tries.last?["madeAt"] as? String)
        let sentTime = try #require(
            try? Date.ISO8601FormatStyle(includingFractionalSeconds: madeAt.contains(".")).parse(madeAt))
        #expect(abs(sentTime.timeIntervalSince(tapped)) < 1)
        #expect(server.requests.last?.path == "/v1/today")

        // Answered, so nothing is left to send.
        _ = await opened()
        #expect(sent(to: "/v1/bubbles/p1/done").count == 4)
    }

    // Still no connection after a restart, and Today comes from a server that hasn't heard: the bubble stays gone and
    // its stars stay counted. Break: the list forgotten by the board, so what you did shows as not done.
    @Test func aWaitingChangeStaysDoneOnTodayReadWithoutIt() async throws {
        server.today = Self.today(["p1", "n1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        await store.skip(try #require(item(store, "n1").answering(on: "2026-12-08")))
        #expect(store.pill?.kind == .note("Skipped", detail: "Basketball"))
        let again = await opened()
        #expect(open(again) == [])
        #expect(again.starTotal == 180)
    }

    // Spec: "Undo on a waiting change takes it off the list". Break: the bubble left gone, or the change sent anyway.
    @Test func undoTakesAWaitingChangeOffTheList() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        await store.undo(try #require(store.pill?.undo))
        #expect(open(store) == ["p1"])
        #expect(store.starTotal == 100)
        let tries = sent(to: "/v1/bubbles/p1/done").count
        _ = await opened()
        #expect(sent(to: "/v1/bubbles/p1/done").count == tries)
    }

    // The connection dropped between the send and its answer, so the server may have it: Undo asks which change it was,
    // with the same id, and undoes that. Break: Undo only on the phone, so the bubble is done again on the next read.
    @Test func undoReachesAServerThatMayHaveIt() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.answers = [.json(.serviceUnavailable, "{}"), .offline, .offline]
        await store.keep(try #require(item(store, "p1").promise))
        let undo = try #require(store.pill?.undo)
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        server.then(.json(.ok, Self.bubble("p1")), for: "/v1/bubbles/p1/undo")
        await store.undo(undo)
        #expect(sent(to: "/v1/bubbles/p1/undo").map { $0["changeId"] } == ["change-p1"])
        #expect(Set(sent(to: "/v1/bubbles/p1/done").map { $0["actionId"] }).count == 1)
        #expect(open(store) == ["p1"])
        #expect(store.starTotal == 100)
    }

    // Spec: "one stuck change never holds up the rest", and a no puts the screen back and says why. Break: the list
    // stopping at the first that fails, or a refused change staying hidden or sent for ever.
    @Test func oneStuckChangeDoesntHoldUpTheRest() async throws {
        server.today = Self.today(["p1", "p2", "p3"])
        let store = await opened()
        for id in ["p1", "p2", "p3"] { await store.keep(try #require(item(store, id).promise)) }
        #expect(store.starTotal == 340)
        server.then(.json(.serviceUnavailable, "{}"), for: "/v1/bubbles/p1/done")
        server.then(.json(.conflict, #"{"error":"not_open"}"#), for: "/v1/bubbles/p2/done")
        server.then(Self.kept("p3"), for: "/v1/bubbles/p3/done")
        server.today = Self.today(["p1", "p2"], total: 180)
        await store.load()
        #expect(open(store) == ["p2"])
        #expect(store.starTotal == 260)
        // The last Did it's own pill, with its Undo, shows ahead of this one.
        #expect(store.refused.all.map(\.why) == ["It was already answered."])
    }

    // Called off with no connection, it still asks "Still want to?". The new day goes after the call-off it makes up
    // for, each with the time of its tap, and has no Undo. Break: the new day sent first, which the server refuses, or
    // either one lost with the app.
    @Test func aNewDayGoesAfterTheCallOffItMakesUpFor() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        let promise = try #require(item(store, "p1").promise)
        await store.callOff(promise, onItsDay: true)
        #expect(open(store) == ["p2"])
        #expect(store.pill?.undo?.waiting == true)
        guard case .stillWant? = store.sheet else { return #expect(Bool(false), "nothing asked") }
        // The new day is tapped with the connection back.
        server.then(
            .json(.ok, #"{"bubble":\#(Self.bubble("p1")),"changeId":"change-p1"}"#), for: "/v1/bubbles/p1/call-off")
        let before = server.requests.count
        await store.newDay(promise, day: "2026-12-11")
        let after = server.requests.dropFirst(before).compactMap(\.path)
        #expect(after.prefix(2) == ["/v1/bubbles/p1/call-off", "/v1/bubbles/p1/new-day"])
        #expect(store.pill?.kind == .note("Promised for Fri, Dec 11", detail: "Basketball"))
        #expect(store.pill?.undo == nil)

        // The new day itself got no answer: it's sent again after a restart, as the same promise.
        server.today = Self.today(["p2"])
        _ = await opened()
        let days = sent(to: "/v1/bubbles/p1/new-day")
        #expect(days.count > 1)
        #expect(Set(days.map { $0["id"] }).count == 1)
        #expect(days.allSatisfy { $0["madeAt"] != nil })
        #expect(sent(to: "/v1/bubbles/p1/call-off").allSatisfy { $0["madeAt"] != nil })
    }

    // Still stuck, the call-off holds back its own new day. Break: the new day sent past it.
    @Test func aNewDayWaitsBehindAStuckCallOff() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        let promise = try #require(item(store, "p1").promise)
        await store.callOff(promise, onItsDay: true)
        await store.newDay(promise, day: "2026-12-11")
        #expect(sent(to: "/v1/bubbles/p1/new-day").isEmpty)
        #expect(
            UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.map(\.made?.day) == [
                nil, "2026-12-11",
            ])
    }

    // Spec: Pick a new day works with no connection. The new promise is on its day at once, for the friend it's for, and
    // a Did it on it waits for it. Break: a promise that shows nowhere until it's sent, or a Did it the server gets
    // before the promise it's about.
    @Test func aNewDayWithNoConnectionIsOnThatDay() async throws {
        server.today = Self.today(["p1"])
        let day = LocalDay.adding(2, to: NudgeDay.of(.now))
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let store = await opened(waiting)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(.json(.ok, Self.nothingComingUp), for: "/v1/coming-up")
        await comingUp.load()
        let promise = try #require(item(store, "p1").promise)
        await store.callOff(promise, onItsDay: true)
        await store.newDay(promise, day: day)
        #expect(comingUp.with("sam").map(\.date) == [day])
        let made = try #require(comingUp.promises.first)
        #expect(made.text == "Basketball" && made.id != "p1")

        // The call-off goes, the new day gets no answer: the Did it stays behind it.
        await store.keep(made)
        server.then(
            .json(.ok, #"{"bubble":\#(Self.bubble("p1")),"changeId":"change-p1"}"#), for: "/v1/bubbles/p1/call-off")
        server.then(.json(.serviceUnavailable, "{}"), for: "/v1/bubbles/p1/new-day")
        await store.load()
        #expect(sent(to: "/v1/bubbles/p1/new-day").count == 1)
        #expect(sent(to: "/v1/bubbles/\(made.id)/done").isEmpty)
    }

    // Once sent, it's still on Coming up until that's read again. Break: a promise made offline that vanishes from
    // Coming up when the connection comes back, or one the server no longer has staying there.
    @Test func aSentChangeStaysOnComingUpUntilItsRead() async throws {
        server.today = Self.today([])
        let day = LocalDay.adding(2, to: NudgeDay.of(.now))
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let store = await opened(waiting)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(.json(.ok, Self.nothingComingUp), for: "/v1/coming-up")
        await comingUp.load()
        _ = await store.make(Self.new(day), reminder: .off)
        server.then(.json(.created, Self.bubble("m1")), for: "/v1/bubbles")
        await store.load()
        #expect(waiting.all.isEmpty)
        #expect(comingUp.promises.map(\.id) == ["m1"])
        server.then(.json(.ok, Self.nothingComingUp), for: "/v1/coming-up")
        await comingUp.load()
        #expect(comingUp.promises.isEmpty)
    }

    // On a weak signal Today doesn't wait more than 5 seconds for what's being sent, and is read again once it's
    // answered. Break: Today not opening until every change has timed out, or keeping the count from before the answer.
    @Test func aWeakSignalDoesntHoldTodayBack() async throws {
        server.today = Self.today(["p1", "p2"])
        let before = await opened()
        await before.keep(try #require(item(before, "p1").promise))
        let held = FakeServer.Held(Self.kept("p1"))
        server.then(.held(held), for: "/v1/bubbles/p1/done")
        let store = TodayStore(
            api: api, clock: clock, retryPause: .zero, waiting: UnsentList(key: "changes-ana", defaults: defaults))
        let reads = server.requests.filter { $0.path == "/v1/today" }.count
        let load = Task { await store.load() }
        await held.sent()
        await clock.waitForSleepers(dueWithin: .seconds(5))
        clock.advance(by: .seconds(5))
        await load.value
        #expect(open(store) == ["p2"])
        #expect(store.starTotal == 180)

        server.today = Self.today(["p2"], total: 190)
        held.release()
        for _ in 0..<5000 where store.starTotal != 190 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(store.starTotal == 190)
        #expect(server.requests.filter { $0.path == "/v1/today" }.count == reads + 2)
    }

    // "Sam cancelled" can't wait on the list, so with a change to the same promise still unsent it isn't sent past it.
    // Break: the server answering for a promise it still has the old way.
    @Test func aSaveThatCantWaitDoesntPassWhatWaits() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        let promise = try #require(item(store, "p1").promise)
        _ = await change(store, promise) { $0.text = "Tennis" }
        #expect(await store.friendCancelled(promise, friend: try #require(promise.friends.first)) == false)
        #expect(sent(to: "/v1/bubbles/p1/friend-cancelled").isEmpty)
    }

    // Undo while the list is being sent, after its change has had its turn: it's undone on the server too. Break: Undo
    // waiting for the next open, with the bubble done on the server until then.
    @Test func undoWhileTheRestIsSentStillGoes() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        let undo = try #require(store.pill?.undo)
        await store.keep(try #require(item(store, "p2").promise))
        let held = FakeServer.Held(Self.kept("p2"))
        server.then(.json(.serviceUnavailable, "{}"), for: "/v1/bubbles/p1/done")
        server.then(.held(held), for: "/v1/bubbles/p2/done")
        let load = Task { await store.load() }
        await held.sent()
        let undoing = Task { await store.undo(undo) }
        for _ in 0..<5000 where open(store) != ["p1"] { try await Task.sleep(for: .milliseconds(1)) }
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        server.then(.json(.ok, Self.bubble("p1")), for: "/v1/bubbles/p1/undo")
        held.release()
        await load.value
        await undoing.value
        #expect(sent(to: "/v1/bubbles/p1/undo").count == 1)
    }

    // "You already promised Sam" about a promise made with no connection stays open when Today is read. Break: the
    // question closing by itself, as the server doesn't have the promise yet.
    @Test func aQuestionAboutAnUnsentPromiseStaysOpen() async throws {
        server.today = Self.today([])
        let store = await opened()
        _ = await store.make(Self.new("2026-12-08"), reminder: .off)
        let asked = try #require(store.alreadyPromised(.call, with: ["sam"], on: "2026-12-08"))
        store.sheet = .alreadyPromised(asked, make: {})
        await store.load()
        #expect(store.sheet?.id == "already-promised-m1")
    }

    // The day strip counts what you did with no connection as the server will: done stays on the day with its friend,
    // skipped leaves it. Break: "0 of 1 done" after a Did it, or a face waiting for a nudge you skipped.
    @Test func theDayStripCountsWhatsWaiting() async throws {
        server.today = Self.today(["p1", "n1"], faces: #"{"id":"sam","name":"Sam","count":2}"#)
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        #expect(store.board?.days.first?.done == 1)
        #expect(store.board?.days.first?.total == 2)
        #expect(store.board?.days.first?.faces.map(\.count) == [2])
        await store.skip(try #require(item(store, "n1").answering(on: "2026-12-08")))
        #expect(store.board?.days.first?.done == 1)
        #expect(store.board?.days.first?.total == 1)
        #expect(store.board?.days.first?.faces.map(\.count) == [1])
    }

    // The answer to a Did it got lost, and the server's total has its stars already. Break: them counted twice.
    @Test func starsTheServerCountedArentAddedAgain() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        server.answers = [.json(.serviceUnavailable, "{}"), .offline, .offline]
        await store.keep(try #require(item(store, "p1").promise))
        #expect(store.starTotal == 180)
        server.today = Self.today(["p2"], total: 180)
        await store.load()
        #expect(store.starTotal == 180)
    }

    // "We caught up" in place of a nudge makes a bubble of its own, and that's the one Undo takes back. Break: Undo sent
    // for the nudge, so the catch-up stays.
    @Test func undoOfACatchUpTakesBackTheBubbleItMade() async throws {
        server.today = Self.today(["n1"])
        let store = await opened()
        server.answers = [.json(.serviceUnavailable, "{}"), .offline, .offline]
        await store.caughtUp(try item(store, "n1"), by: .call)
        #expect(open(store) == [])
        #expect(store.starTotal == 100 + CountsAs.call.stars)
        let made = try #require(sent(to: "/v1/friends/sam/caught-up").first?["id"] as? String)
        server.then(Self.kept(made), for: "/v1/friends/sam/caught-up")
        server.then(.json(.ok, Self.bubble(made)), for: "/v1/bubbles/\(made)/undo")
        await store.undo(try #require(store.pill?.undo))
        #expect(sent(to: "/v1/bubbles/\(made)/undo").map { $0["changeId"] } == ["change-\(made)"])
        #expect(open(store) == ["n1"])
        #expect(store.starTotal == 100)
    }

    // Spec: "We caught up" works with no connection, from Friends too, with what to remember. Its pill has Undo, its stars
    // show and "Catch up with Sam" leaves Today; it goes out later once, with the day it was tapped. Break: "Couldn't
    // save that", the words lost, the nudge still there, or a second catch-up.
    @Test func caughtUpFromFriendsWithNoConnectionWaits() async throws {
        server.today = Self.today(["n1", "p1"])
        let store = await opened()
        let id = UUID()
        let friends = FriendsStore(api: api)
        let answer = await friends.caughtUp(
            "sam", name: "Sam", id: id, countsAs: .call, remember: "New garden", day: nil, keptBy: store)
        guard case .failed = answer else { return #expect(Bool(false), "didn't wait") }
        #expect(store.pill?.kind == .done(.call, "Sam", stars: CountsAs.call.stars, keptYourWord: 0))
        #expect(open(store) == ["p1"])
        #expect(store.starTotal == 100 + CountsAs.call.stars)

        let path = "/v1/friends/sam/caught-up"
        let made = id.uuidString.lowercased()
        server.then(Self.kept(made), for: path)
        _ = await opened()
        let sent = sent(to: path)
        #expect(sent.count == 2)
        #expect(sent.first == sent.last)
        #expect(sent.last?["id"] == AnyHashable(made))
        #expect(sent.last?["details"] == AnyHashable("New garden"))
        #expect(sent.last?["madeAt"] != nil)
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    // Undo of one from Friends, before it's sent: the nudge and the stars are back. Break: the stars left in the total,
    // or the catch-up sent anyway.
    @Test func undoOfOneFromFriendsPutsTheNudgeBack() async throws {
        server.today = Self.today(["n1"])
        let store = await opened()
        _ = await FriendsStore(api: api).caughtUp(
            "sam", name: "Sam", id: UUID(), countsAs: .call, remember: "", day: nil, keptBy: store)
        await store.undo(try #require(store.pill?.undo))
        #expect(open(store) == ["n1"])
        #expect(store.starTotal == 100)
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    /// The nudge promised, as the server answers.
    private static func promised(_ id: String, day: String) -> FakeServer.Answer {
        let made = bubble(id).replacingOccurrences(of: #""state":"done""#, with: #""state":"open""#)
            .replacingOccurrences(of: "2026-12-08", with: day)
        return .json(.ok, made.dropLast() + #","changeId":"change-\#(id)"}"#)
    }

    // Spec: Promise works with no connection. The nudge is a promise where it sits, with its card, still after a restart
    // on a Today that hasn't heard, and a Did it on it goes after it. Break: the nudge back, a promise with nothing to
    // open, or Did it sent first, which the server refuses.
    @Test func aNudgePromisedWithNoConnectionIsAPromiseAtOnce() async throws {
        server.today = Self.today(["n1", "p1"])
        let store = await opened()
        await store.promise(try item(store, "n1"), on: "2026-12-08", today: "2026-12-08")
        #expect(store.pill?.kind == .promised("today", bubbleId: "n1"))
        #expect(store.pill?.undo?.waiting == true)
        store.addTime("n1")
        #expect(store.sheet?.id == "card-n1")

        let again = await opened()
        let promise = try #require(item(again, "n1").promise)
        #expect(promise.text == "Basketball")
        #expect(promise.friends.map(\.shortName) == ["Sam"])
        await again.keep(promise)
        #expect(open(again) == ["p1"])

        server.then(Self.promised("n1", day: "2026-12-08"), for: "/v1/bubbles/n1/promise")
        server.then(Self.kept("n1"), for: "/v1/bubbles/n1/done")
        let before = server.requests.count
        server.today = Self.today(["p1"], total: 180)
        await again.load()
        #expect(
            server.requests.dropFirst(before).compactMap(\.path) == [
                "/v1/bubbles/n1/promise", "/v1/bubbles/n1/done", "/v1/today",
            ])
        let tries = sent(to: "/v1/bubbles/n1/promise")
        #expect(Set(tries.map { $0["actionId"] }).count == 1)
        #expect(Set(tries.map { $0["madeAt"] }).count == 1 && tries.allSatisfy { $0["madeAt"] != nil })
    }

    // Promised for a later day, it leaves Today and Coming up has it, until Undo. Break: a promise made offline that
    // shows nowhere, or one undone that stays on Coming up.
    @Test func aNudgePromisedForALaterDayIsOnComingUp() async throws {
        server.today = Self.today(["n1"])
        let day = LocalDay.adding(2, to: NudgeDay.of(.now))
        server.then(.json(.ok, #"{"days":[],"months":[],"noDayYet":[],"repeating":[]}"#), for: "/v1/coming-up")
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let store = await opened(waiting)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        await comingUp.load()
        await store.promise(try item(store, "n1"), on: day, today: "2026-12-08")
        #expect(open(store) == [])
        #expect(comingUp.state == .loaded(days: comingUp.with("sam"), months: []))
        #expect(comingUp.promises.map(\.id) == ["n1"])
        #expect(comingUp.with("sam").map(\.date) == [day])
        await store.undo(try #require(store.pill?.undo))
        #expect(comingUp.state == .loaded(days: [], months: []))
        #expect(try item(store, "n1").nudge != nil)
    }

    private static func new(_ day: String, id: String = "m1") -> PromiseItem {
        .init(
            id: id,
            .init(text: "Call", details: "", countsAs: .call, day: day, time: "18:00", place: "", friendIds: ["sam"]),
            friends: [.init(id: "sam", shortName: "Sam", contactId: nil, state: "open")])
    }

    // Spec: making a promise works with no connection. It's on Today at once with its time and stars, still after a
    // restart, and goes out before Today is read, with the card's id, the time it was made and its Remind me, then the
    // Did it on it. Break: a promise that shows nowhere, shows twice, or goes out twice as two.
    @Test func aPromiseMadeWithNoConnectionIsOnTodayAtOnce() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        #expect(await store.make(Self.new("2026-12-08"), reminder: .off) == nil)
        #expect(open(store) == ["p1", "m1"])

        let again = await opened()
        #expect(open(again) == ["p1", "m1"])
        let made = try item(again, "m1")
        #expect(made.label == "Promise · 6 PM")
        #expect(made.stars == CountsAs.call.stars)
        #expect(made.friends.map(\.shortName) == ["Sam"])
        #expect(again.board?.days.first?.faces.map(\.count) == [1])
        await again.keep(try #require(made.promise))
        #expect(open(again) == ["p1"])

        server.then(.json(.created, Self.bubble("m1")), for: "/v1/bubbles")
        server.then(Self.kept("m1"), for: "/v1/bubbles/m1/done")
        let before = server.requests.count
        await again.load()
        #expect(
            server.requests.dropFirst(before).compactMap(\.path) == [
                "/v1/bubbles", "/v1/bubbles/m1/done", "/v1/today",
            ])
        let tries = sent(to: "/v1/bubbles")
        #expect(tries.count > 1 && tries.allSatisfy { $0["id"] == AnyHashable("m1") && $0["madeAt"] != nil })
        #expect(Set(tries.map { $0["madeAt"] }).count == 1)
        #expect(tries.last?["reminder"] == tries.first?["reminder"] && tries.last?["reminder"] != nil)
    }

    // Made for a later day, it's on Coming up on that day, and once when the server had it all along. Break: a promise
    // for Thursday showing nowhere until the connection is back, or in two rows after an answer that got lost.
    @Test func aPromiseMadeForALaterDayIsOnComingUpOnce() async throws {
        server.today = Self.today([])
        let day = LocalDay.adding(2, to: NudgeDay.of(.now))
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let store = await opened(waiting)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        server.then(.json(.ok, #"{"days":[],"months":[],"noDayYet":[],"repeating":[]}"#), for: "/v1/coming-up")
        await comingUp.load()
        #expect(await store.make(Self.new(day), reminder: .on) == nil)
        #expect(open(store) == [])
        #expect(comingUp.with("sam").map(\.date) == [day])

        let row = Self.bubble("m1").replacingOccurrences(of: "2026-12-08", with: day)
            .replacingOccurrences(of: #""state":"done""#, with: #""state":"open""#)
        server.then(
            .json(
                .ok,
                #"{"days":[{"date":"\#(day)","name":"Thu","items":[{"type":"promise","promise":\#(row)}]}],"#
                    + #""months":[],"noDayYet":[],"repeating":[]}"#), for: "/v1/coming-up")
        await comingUp.load()
        #expect(comingUp.promises.map(\.id) == ["m1"])
        #expect(comingUp.promises.map(\.text) == ["Basketball"])
    }

    // The server's no is the card's to say, and nothing is left to send. Break: a promise that can't be made staying on
    // Today, or sent again on every open.
    @Test func aPromiseTheServerRefusesIsNotKept() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.then(.json(.badRequest, #"{"error":"past_day"}"#), for: "/v1/bubbles")
        #expect(await store.make(Self.new("2026-12-08"), reminder: .on) != nil)
        await store.load()
        #expect(open(store) == ["p1"])
        #expect(sent(to: "/v1/bubbles").count == 1)
    }

    // Spec: deleting a promise works with no connection: gone at once, still after a restart, and sent with the day it
    // was tapped. Break: it coming back, "Couldn't save", or a late delete the server takes for one on its day.
    @Test func aPromiseDeletedWithNoConnectionStaysGone() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        await store.delete(try #require(item(store, "p1").promise))
        #expect(open(store) == ["p2"])
        #expect(store.pill?.kind == .note("Deleted", detail: TodayStore.Pill.deletedTo, sentence: true))

        let again = await opened()
        #expect(open(again) == ["p2"])
        let deletes = server.requests.filter { $0.method == .delete }.compactMap(\.path)
        #expect(deletes.count > 1 && Set(deletes).count == 1)
        let path = try #require(deletes.first)
        #expect(path.hasPrefix("/v1/bubbles/p1?madeAt="))

        server.then(.json(.noContent, ""), for: path)
        server.today = Self.today(["p2"])
        await again.load()
        #expect(open(again) == ["p2"])
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    /// The promise's card open, with `change` made on it and saved.
    private func change(
        _ store: TodayStore, _ promise: PromiseItem, known: [PromiseItem.Friend] = [],
        _ change: (inout PromiseCalls.Fields) -> Void
    ) async -> InPlaceEdits {
        let edits = store.editing(promise.id, promise: true, from: .init(promise))
        edits.card = (promise, known)
        var fields = edits.shown
        change(&fields)
        edits.change(fields)
        await edits.settle()
        return edits
    }

    // Spec: changing a promise works with no connection. Its bubble has the new words, time and friend at once, in its
    // place and once, still after a restart, and each change goes out in order before Today is read. Break: the old
    // words coming back, "Couldn't save", two bubbles, or a second change that sends the first one's words again.
    @Test func aPromiseChangedWithNoConnectionShowsTheChange() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        let noah = PromiseItem.Friend(id: "noah", shortName: "Noah", contactId: nil, state: "open")
        let edits = await change(store, try #require(item(store, "p1").promise), known: [noah]) {
            $0.text = "Tennis"
            $0.friendIds.append("noah")
        }
        #expect(edits.line == .saved && edits.refusal == nil)
        _ = await change(store, try #require(item(store, "p1").promise), known: [noah]) { $0.time = "18:00" }

        let again = await opened()
        #expect(open(again) == ["p1", "p2"])
        let changed = try item(again, "p1")
        #expect(changed.title == "Tennis")
        #expect(changed.label == "Promise · 6 PM")
        #expect(changed.friends.map(\.shortName) == ["Sam", "Noah"])
        #expect(changed.stars == 80)

        let answer = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble("p1")),"changeId":null}"#)
        server.answers = [answer, answer]
        let before = sent(to: "/v1/bubbles/p1").count
        await again.load()
        let late = sent(to: "/v1/bubbles/p1").dropFirst(before)
        #expect(late.map { Set($0.keys) } == [["text", "friendIds", "madeAt"], ["time", "madeAt"]])
        #expect(server.requests.last?.path == "/v1/today")
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    // Moved to a later day, it leaves today and is on Coming up, once. Break: it staying on today, or on both days.
    @Test func aPromiseMovedWithNoConnectionIsOnItsNewDay() async throws {
        server.today = Self.today(["p1", "p2"])
        let day = LocalDay.adding(2, to: NudgeDay.of(.now))
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let store = await opened(waiting)
        let comingUp = ComingUpStore(api: api, waiting: waiting)
        let row = Self.bubble("p1").replacingOccurrences(of: "2026-12-08", with: LocalDay.adding(1, to: day))
            .replacingOccurrences(of: #""state":"done""#, with: #""state":"open""#)
        server.then(
            .json(
                .ok,
                #"{"days":[{"date":"\#(LocalDay.adding(1, to: day))","name":"Fri","items":["#
                    + #"{"type":"promise","promise":\#(row)}]}],"months":[],"noDayYet":[],"repeating":[]}"#),
            for: "/v1/coming-up")
        await comingUp.load()
        #expect(comingUp.promises.map(\.id) == ["p1"])
        _ = await change(store, try #require(item(store, "p1").promise)) { $0.day = day }
        #expect(open(store) == ["p2"])
        #expect(comingUp.promises.map(\.day) == [day])
    }

    // Did it right after a change on its card: the change goes first, so the server hasn't closed the promise yet.
    // Break: the change sent after the Did it, and refused as already answered.
    @Test func aChangeGoesBeforeTheDidItTappedAfterIt() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        let promise = try #require(item(store, "p1").promise)
        let edits = store.editing("p1", promise: true, from: .init(promise))
        edits.card = (promise, [])
        var fields = edits.shown
        fields.text = "Tennis"
        edits.change(fields)
        await store.keep(promise)
        #expect(open(store) == ["p2"])
        let kept = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all
        #expect(kept.map(\.changed?.text) == ["Tennis", nil])

        server.then(
            .json(.ok, #"{"bubble":\#(Self.bubble("p1")),"changeId":null}"#), for: "/v1/bubbles/p1")
        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        let before = server.requests.count
        await store.load()
        #expect(
            server.requests.dropFirst(before).compactMap(\.path) == [
                "/v1/bubbles/p1", "/v1/bubbles/p1/done", "/v1/today",
            ])
    }

    // The server's no to a change sent later: the promise goes back to what the server has, and a pill says why.
    // Break: the refused day staying on the bubble, or the change sent again on every open.
    @Test func aChangeTheServerRefusesLaterGoesBack() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        _ = await change(store, try #require(item(store, "p1").promise)) { $0.text = "Tennis" }
        server.then(.json(.conflict, #"{"error":"not_open"}"#), for: "/v1/bubbles/p1")
        await store.load()
        #expect(try item(store, "p1").title == "Basketball")
        #expect(store.pill?.kind == .refused("Tennis", why: "It was already answered.", next: false))
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    // Spec: "a pill stays until you close it", and "several at once share one pill": a tap shows each and its reason.
    // Break: a no that goes by itself after 6 s or when Nudge is closed, only the last one said, or one that can't be
    // closed.
    @Test func whatTheServerRefusesIsSaidUntilYouCloseIt() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        for id in ["p1", "p2"] { await store.keep(try #require(item(store, id).promise)) }
        server.then(.json(.conflict, #"{"error":"not_open"}"#), for: "/v1/bubbles/p1/done")
        server.then(.json(.conflict, #"{"error":"too_old"}"#), for: "/v1/bubbles/p2/done")
        await store.load()
        #expect(store.pill?.kind == .refusedSeveral(2) && store.starTotal == 100)
        await clock.waitForSleepers()
        clock.advance(by: .seconds(60))

        let later = await opened()
        #expect(later.pill?.kind == .refusedSeveral(2))
        later.openRefused()
        #expect(later.pill?.kind == .refused("Basketball", why: "It was already answered.", next: true))
        later.closeRefused()
        #expect(later.pill?.kind == .refused("Basketball", why: "That was more than 6 days ago.", next: false))
        later.closeRefused()
        #expect(later.pill == nil)
        #expect(await opened().pill == nil)
    }

    // Spec: "later changes to something that was never saved go with it, in the same pill". Break: a Did it sent for a
    // promise the server never made, a second pill for it, or its stars left in the total.
    @Test func whatFollowsAPromiseNeverSavedGoesWithIt() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        #expect(await store.make(Self.new("2026-12-08"), reminder: .off) == nil)
        await store.keep(try #require(item(store, "m1").promise))
        #expect(store.starTotal != 100)
        server.then(.json(.badRequest, #"{"error":"past_day"}"#), for: "/v1/bubbles")
        await store.load()
        let name = Self.new("2026-12-08").line
        #expect(
            store.pill?.kind == .refused(name, why: "That day has passed. Pick another.", next: false))
        #expect(open(store) == ["p1"] && store.starTotal == 100)
        #expect(sent(to: "/v1/bubbles/m1/done").isEmpty)
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
    }

    /// A nudge promised when the server broke, so it may have the promise, then Undo with no connection.
    private func promisedAndUndone() async throws -> TodayStore {
        server.today = Self.today(["n1"])
        let store = await opened()
        server.then(.json(.internalServerError, "{}"), for: "/v1/bubbles/n1/promise")
        await store.promise(try item(store, "n1"), on: "2026-12-08", today: "2026-12-08")
        await store.undo(try #require(store.pill?.undo))
        #expect(waitingIds() == [true])
        return store
    }

    /// For each change waiting, whether it's undone.
    private func waitingIds() -> [Bool] {
        UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.map(\.undone)
    }

    // The same nudge promised again after Undo, and that undone too or not: the first Undo still goes out. Break: the
    // server keeping a promise you took back, or the second promise lost with the first.
    @Test(arguments: [true, false]) func aNudgePromisedAgainAfterUndo(undoneToo: Bool) async throws {
        let store = try await promisedAndUndone()
        await store.promise(try item(store, "n1"), on: "2026-12-08", today: "2026-12-08")
        #expect(waitingIds() == [true, false])
        if undoneToo { await store.undo(try #require(store.pill?.undo)) }

        let promised = Self.promised("n1", day: "2026-12-08")
        server.answers = [promised, .json(.ok, Self.bubble("n1"))] + (undoneToo ? [] : [promised])
        let before = server.requests.count
        await store.load()
        let promise = "/v1/bubbles/n1/promise"
        #expect(
            server.requests.dropFirst(before).compactMap(\.path)
                == [promise, "/v1/bubbles/n1/undo"] + (undoneToo ? [] : [promise]) + ["/v1/today"])
        #expect(waitingIds() == [])
    }

    // Undo of a promise the server may have takes the Did it on it along, unless the server says it's too late: the
    // promise stands then, and so does the Did it. Break: the Did it and its stars lost with nothing said, or sent for a
    // promise that was undone.
    @Test(arguments: [true, false]) func whatFollowsComesBackWhenItsTooLateToUndo(tooLate: Bool) async throws {
        server.today = Self.today(["n1"])
        let store = await opened()
        server.then(.json(.internalServerError, "{}"), for: "/v1/bubbles/n1/promise")
        await store.promise(try item(store, "n1"), on: "2026-12-08", today: "2026-12-08")
        let undo = try #require(store.pill?.undo)
        await store.keep(try #require(item(store, "n1").promise))
        #expect(open(store) == [])
        await store.undo(undo)
        #expect(open(store) == ["n1"] && store.starTotal == 100 && waitingIds() == [true, true])

        let no = FakeServer.Answer.json(.conflict, #"{"error":"too_late"}"#)
        server.answers =
            [Self.promised("n1", day: "2026-12-08")]
            + (tooLate ? [no, Self.kept("n1")] : [.json(.ok, Self.bubble("n1"))])
        let before = sent(to: "/v1/bubbles/n1/done").count
        await store.load()
        #expect(sent(to: "/v1/bubbles/n1/done").count == before + (tooLate ? 1 : 0))
        #expect(waitingIds() == [])
    }

    // The server no longer has the promise you undid (an earlier Undo got through and its answer was lost), or its answer
    // can't be read. Break: the Did it that went with it sent anyway, with stars for something you undid.
    @Test(arguments: [
        FakeServer.Answer.json(.notFound, #"{"error":"not_found"}"#), .json(.ok, "{"),
    ]) func whatFollowsStaysUndone(answer: FakeServer.Answer) async throws {
        server.today = Self.today(["n1"])
        let store = await opened()
        server.then(.json(.internalServerError, "{}"), for: "/v1/bubbles/n1/promise")
        await store.promise(try item(store, "n1"), on: "2026-12-08", today: "2026-12-08")
        let undo = try #require(store.pill?.undo)
        await store.keep(try #require(item(store, "n1").promise))
        await store.undo(undo)

        server.answers = [Self.promised("n1", day: "2026-12-08"), answer]
        let before = sent(to: "/v1/bubbles/n1/done").count
        await store.load()
        #expect(sent(to: "/v1/bubbles/n1/done").count == before)
        #expect(waitingIds() == [] && store.refused.all.isEmpty)
    }

    // Too late to undo, so it's done after all, and Today is read again. Break: its stars missing and its bubble back;
    // or its stars added twice, when the last read had them already.
    @Test(arguments: [true, false]) func tooLateToUndoIsDoneAgain(counted: Bool) async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.then(.json(.internalServerError, "{}"), for: "/v1/bubbles/p1/done")
        await store.keep(try #require(item(store, "p1").promise))
        let done = Self.today([], total: 180)
        if counted { server.today = done }
        await store.undo(try #require(store.pill?.undo))
        #expect(store.starTotal == (counted ? 180 : 100))

        server.today = done
        server.answers = [Self.kept("p1"), .json(.conflict, #"{"error":"too_late"}"#)]
        let reads = server.requests.filter { $0.path == "/v1/today" }.count
        await store.sendWaiting()
        for _ in 0..<2000 where server.requests.filter({ $0.path == "/v1/today" }).count == reads || store.settling {
            try await Task.sleep(for: .milliseconds(1))
        }
        for _ in 0..<2000 where store.starTotal != 180 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(store.starTotal == 180 && open(store) == [])
    }

    // Break: a long promise's words filling the screen in a pill that doesn't go by itself.
    @Test func aLongNameIsCutInThePill() {
        let long = String(repeating: "Order a cake ", count: 10)
        let change = WaitingChange(id: "c", bubbleId: "p1", what: .skip, madeAt: .now, name: long)
        #expect(change.shownName == "Order a cake Order a cake Order a cake…")
    }

    // A sign-in that ended isn't a no: the change waits for the same account. Break: a 401 dropping what you did.
    @Test func aSignInThatEndedKeepsTheChange() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        server.answers = [.json(.unauthorized, #"{"error":"unauthorized"}"#)]
        await store.keep(try #require(item(store, "p1").promise))
        #expect(open(store) == [])
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.map(\.bubbleId) == ["p1"])
    }

    // Signing out leaves nothing of yours on the phone. Break: the next person's phone sending your Did it, or a promise's
    // name kept in what the server refused.
    @Test func signingOutForgetsWhatsWaiting() async throws {
        server.today = Self.today(["p1", "p2"])
        let store = await opened()
        for id in ["p1", "p2"] { await store.keep(try #require(item(store, id).promise)) }
        server.then(.json(.conflict, #"{"error":"not_open"}"#), for: "/v1/bubbles/p1/done")
        await store.load()
        #expect(store.waiting.all.count == 1 && store.refused.all.count == 1)
        store.forgetWaiting()
        #expect(UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults).all.isEmpty)
        #expect(await opened().refused.all.isEmpty)
    }

    // Spec: "the line under the title counts them". Break: nothing on the screen saying Nudge couldn't be reached after a
    // Did it on a page read a minute ago, "1 changes", or the count staying once they're saved.
    @Test func theLineCountsWhatWaits() async throws {
        server.today = Self.today(["p1", "p2"])
        let waiting = UnsentList<WaitingChange>(key: "changes-ana", defaults: defaults)
        let line = LastUpdated()
        line.waiting = { waiting.all.count }
        let store = TodayStore(api: api, clock: clock, retryPause: .zero, waiting: waiting, lastUpdated: line)
        await store.load()
        #expect(line.line(for: .today) == nil)
        await store.keep(try #require(item(store, "p1").promise))
        #expect(line.line(for: .today) == "Can't reach Nudge · 1 change will save later")
        await store.keep(try #require(item(store, "p2").promise))
        #expect(line.line(for: .today) == "Can't reach Nudge · 2 changes will save later")

        for id in ["p1", "p2"] { server.then(Self.kept(id), for: "/v1/bubbles/\(id)/done") }
        await store.load()
        #expect(waiting.all.isEmpty && line.line(for: .today) == nil)
    }

    // Spec, "Signing out": what waits is sent first, then it asks about what's left. Break: signed out with a Did it
    // lost and nothing asked, or asked about one the server has just saved.
    @Test func signingOutSendsWhatWaitsThenAsks() async throws {
        server.today = Self.today(["p1"])
        let store = await opened()
        await store.keep(try #require(item(store, "p1").promise))
        let notes = NoteListStore(
            api: api, account: "ana", friends: { [] }, defaults: defaults, clock: ContinuousClock())
        let checkIn = CheckInStore(source: CheckInServer([]), account: "ana", defaults: defaults) { "2026-12-08" }
        #expect(await SignOut.sending(notes: notes, today: store, checkIn: checkIn) == .unsaved(0, changes: 1))
        #expect(SignOut.question(0, changes: 1) == "1 change isn't saved yet. Sign out anyway?")
        #expect(SignOut.question(1, changes: 1) == "2 changes aren't saved yet. Sign out anyway?")

        server.then(Self.kept("p1"), for: "/v1/bubbles/p1/done")
        #expect(await SignOut.sending(notes: notes, today: store, checkIn: checkIn) == nil)
    }
}

import Foundation
import HTTPTypes
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// Promise on a nudge is one tap (specs/011-one-tap-promise): it's promised for the nudge's own day with its own
/// words, stays on the board as a promise, and the pill offers Add a time.
@MainActor struct OneTapPromiseTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// "Bring Noah some soup", a today-only nudge for Noah, counting as Help.
    private static func soup(kind: String = "nudge", type: String? = "just_in_time", renews: Bool = false) -> String {
        // A promise has its day; a today-only nudge has none.
        let day = kind == "promise" ? #""2026-12-15""# : "null"
        return
            #"{"id":"n1","kind":"\#(kind)","nudgeType":\#(type.map { "\"\($0)\"" } ?? "null"),"text":"Bring Noah some soup","#
            + #""details":"Chicken broth","countsAs":"help","stars":80,"day":\#(day),"time":null,"state":"open","#
            + #""label":"Nudge · today only","line":null,"place":null,"firstDay":\#(day),"keptYourWord":false,"#
            + #""bonusStars":0,"makesUpForBubbleId":null,"friends":[{"id":"noah","shortName":"Noah","state":"open","#
            + #""doneOn":null}]\#(renews ? #","renewsRhythmFor":[{"friendId":"noah","nextDueOn":"2027-01-15"}]"# : "")}"#
    }

    private static func today(_ bubble: String) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-15","name":"Tue","bubbles":[\#(bubble)],"#
                + #""friends":[],"done":0,"total":1}]}"#)
    }

    /// The promise answer with its change, for Undo (specs/011 S1).
    private static func withChange(_ bubble: String, _ changeId: String = "change-1") -> String {
        String(bubble.dropLast()) + #","changeId":"\#(changeId)"}"#
    }

    private func store(_ nudge: String = soup(), clock: ManualClock = ManualClock(), then answers: [FakeServer.Answer])
        async -> (TodayStore, FakeServer)
    {
        let transport = FakeServer([Self.today(nudge)] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: clock, retryPause: .seconds(1))
        await store.load()
        return (store, transport)
    }

    // Spec "Promise is one tap": one call with the nudge's day, no time asked; the bubble stays (now a promise) and the
    // pill says "Promised for today" with Add a time. Break: a second sheet, a time sent, or the bubble hidden.
    @Test func promiseIsOneTapForTheNudgesDay() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: soup.nudge?.day ?? "2026-12-15", today: "2026-12-15")
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/bubbles/n1/promise" }?.1)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: AnyHashable])
        #expect(body["day"] as? String == "2026-12-15")
        #expect(body["time"] == nil)
        #expect(body["countsAs"] as? String == "help")
        #expect(store.sheet == nil)
        #expect(store.pill?.kind == .promised("today", bubbleId: "n1"))
        #expect(store.board?.days.first?.open.first?.promise?.text == "Bring Noah some soup")
    }

    // A promise's notifications are on for everyone, so iOS asks to allow them once one is made (specs/012-reminders,
    // decision 7; Tim, 2026-12-28). Break: a nudge promised with one tap that never asks, or a refused one that does.
    @Test(arguments: [(HTTPResponse.Status.ok, true), (.conflict, false)])
    func promisingANudgeAsksForNotifications(status: HTTPResponse.Status, asks: Bool) async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let answer = status == .ok ? promised : #"{"error":"already_promised"}"#
        let (store, _) = await store(then: [.json(status, answer), Self.today(promised)])
        var asked = false
        store.askToNotify = { asked = true }
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        #expect(asked == asks)
    }

    // Code review, 2026-12-16: words changed on the nudge's sheet go into the promise, and the nudge's changes go with
    // it. Break: the promise made with the old words, or its own sheet later showing the nudge's changes (and saving
    // them as a nudge's).
    @Test func promisingTakesTheWordsAsShownAndStartsAfresh() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        let edits = store.editing(
            "n1", promise: false,
            from: .init(
                text: "Bring Noah some soup", details: "Chicken broth", countsAs: .help, day: "2026-12-15", time: nil,
                place: "", friendIds: ["noah"]))
        edits.typing = true
        var mine = edits.shown
        mine.text = "Bring Noah soup and bread"
        edits.change(mine)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/bubbles/n1/promise" }?.1)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: AnyHashable])
        #expect(body["text"] as? String == "Bring Noah soup and bread")
        #expect(store.inPlace["n1"] == nil)
    }

    // Every promised pill offers Add a time, also for a nudge that renews a rhythm (here Noah is due, so keeping it
    // would). Seen in the simulator, 2026-12-15: the birthday's pill lost Add a time.
    @Test func aNudgeThatAlsoRenewsARhythmStillOffersAddATime() async throws {
        let promised = Self.soup(kind: "promise", type: nil, renews: true)
        let (store, _) = await store(
            Self.soup(renews: true), then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        #expect(soup.renewsRhythm)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        #expect(store.pill?.kind == .promised("today", bubbleId: "n1"))
    }

    // Spec "Undo" (specs/011, I3): the pill's Undo takes back the promise by its change, and Today shows the same
    // nudge again. Break: no Undo on the pill, or Undo sent without the change's id.
    @Test func undoOnThePillGivesBackTheNudge() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(then: [
            .json(.ok, Self.withChange(promised)), Self.today(promised), .json(.ok, Self.soup()),
            Self.today(Self.soup()),
        ])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        let undo = try #require(store.pill?.undo)
        #expect(undo == TodayStore.Undo(bubbleId: "n1", changeId: "change-1"))
        await store.undo(undo)
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/bubbles/n1/undo" }?.1)
        let body = try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: AnyHashable]
        #expect(body?["changeId"] as? String == "change-1")
        #expect(store.board?.days.first?.open.first?.nudge != nil)
        #expect(store.board?.days.first?.open.first?.promise == nil)
    }

    // A promise the server answers without a change (made before Undo could take it back) offers no Undo. Break: an
    // Undo button the server can only refuse.
    @Test func noChangeNoUndo() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, _) = await store(then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        #expect(store.pill?.kind == .promised("today", bubbleId: "n1"))
        #expect(store.pill?.undo == nil)
    }

    // Each try of one tap sends the same actionId, so a promise whose answer was lost answers the same change, and
    // Undo still works. Break: a new id per try (the server would answer no change), or no id at all.
    @Test func aRetriedTapSendsTheSameActionId() async throws {
        let clock = ManualClock()
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(
            clock: clock, then: [.offline, .json(.ok, Self.withChange(promised)), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        let promising = Task { await store.promise(soup, on: "2026-12-15", today: "2026-12-15") }
        await clock.waitForSleepers()
        clock.advance(by: .seconds(1))
        await promising.value
        let ids = zip(transport.requests, transport.bodies).filter { $0.0.path == "/v1/bubbles/n1/promise" }.map {
            (try? JSONSerialization.jsonObject(with: Data($0.1.utf8)) as? [String: AnyHashable])?["actionId"] as? String
        }
        #expect(ids.count == 2)
        #expect(Set(ids).count == 1 && ids.first.flatMap { $0 } != nil)
        #expect(store.pill?.undo?.changeId == "change-1")
    }

    // Spec: Add a time opens the promise's card, with its Time of day question, and the pill goes, Undo with it. Break: the pill
    // staying with an Undo the server would refuse once a time is saved.
    @Test func addTimeOpensThePromiseAndTakesThePillAway() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, _) = await store(then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        store.addTime("n1")
        #expect(store.pill == nil)
        #expect(store.sheet?.id == "card-n1")
    }

    // An earlier try made the promise (its answer lost) for another day: the server answers it as it is, and the pill
    // names that day. Break: "Promised for today" over a promise on Thu.
    @Test func thePillNamesTheDayTheServerHolds() async throws {
        let thursday = Self.soup(kind: "promise", type: nil).replacingOccurrences(of: "2026-12-15", with: "2026-12-17")
        let (store, _) = await store(then: [.json(.ok, thursday), Self.today(thursday)])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        #expect(store.pill?.kind == .promised("Thu 17", bubbleId: "n1"))
    }

    // Add a time before Today has read the promise again (here that read fails): it opens the promise just saved.
    // Break: the pill goes and nothing opens.
    @Test func addTimeWorksBeforeTodayReadsAgain() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, _) = await store(then: [.json(.ok, promised), .offline, .offline, .offline])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        store.addTime("n1")
        #expect(store.pill == nil)
        #expect(store.sheet?.id == "card-n1")
    }

    // A nudge from an earlier day still on Today is promised for today: the server refuses a day gone by (CodeRabbit
    // on #381). Break: its own day sent, refused as past_day on every tap.
    @Test func aNudgeFromAnEarlierDayIsPromisedForToday() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(then: [.json(.ok, promised), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-14", today: "2026-12-15")
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/bubbles/n1/promise" }?.1)
        let body = try JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: AnyHashable]
        #expect(body?["day"] as? String == "2026-12-15")
    }

    // Before Today reads again, Add a time opens the promise as the server answered it, with its Kept your word bonus
    // (CodeRabbit on #381). Break: the card without the bonus warning.
    @Test func addTimeBeforeTodayReadsAgainKeepsWhatTheServerSaid() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
            .replacingOccurrences(of: #""keptYourWord":false"#, with: #""keptYourWord":true"#)
        let (store, _) = await store(
            Self.soup(renews: true), then: [.json(.ok, promised), .offline, .offline, .offline])
        let soup = try #require(store.board?.days.first?.open.first)
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        store.addTime("n1")
        guard case .card(.edit(let promise)) = store.sheet else {
            Issue.record("Add a time should open the promise")
            return
        }
        #expect(promise.keptYourWord)
    }

    // An answer the phone can't read may well have saved: Today reads again, and so does Coming up, where a promise
    // for a later day shows. Break: Coming up keeping its old list (from CodeRabbit).
    @Test func anUnreadableAnswerReadsComingUpAgainToo() async throws {
        let (store, _) = await store(then: [.json(.ok, "{}"), Self.today(Self.soup())])
        let soup = try #require(store.board?.days.first?.open.first)
        var comingUpRead = false
        store.afterSave = { comingUpRead = true }
        await store.promise(soup, on: "2026-12-17", today: "2026-12-15")
        for _ in 0..<20 where !comingUpRead { await Task.yield() }
        #expect(comingUpRead)
    }

    // Two taps before the first promise is back (a double tap on a day, or Tomorrow then Fri): one promise goes out.
    // Break: a second call, refused as not open, whose "Couldn't save" pill hides "Promised for tomorrow".
    @Test func aSecondTapWhileTheFirstIsOnItsWayDoesNothing() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        // The first answer is held until the second tap has come, so the two taps overlap however the machine is loaded.
        // (Started side by side with `async let`, the second could come after the first was done and send a second call;
        // nothing answers that one, so it retried on the test's clock for ever and froze the whole run.)
        let held = FakeServer.Held(.json(.ok, promised))
        let (store, transport) = await store(then: [.held(held), Self.today(promised)])
        let soup = try #require(store.board?.days.first?.open.first)
        let first = Task { await store.promise(soup, on: "2026-12-15", today: "2026-12-15") }
        await held.sent()
        await store.promise(soup, on: "2026-12-17", today: "2026-12-15")
        held.release()
        await first.value
        #expect(transport.requests.filter { $0.path == "/v1/bubbles/n1/promise" }.count == 1)
        #expect(store.pill?.kind == .promised("today", bubbleId: "n1"))
    }

    /// Everything on `store` while the promise's answer is still on its way.
    private func whileSaving(_ day: String, _ answer: FakeServer.Answer, reads: FakeServer.Answer) async throws -> (
        store: TodayStore, during: TodayBoard.Item?, clearing: Bool
    ) {
        let held = FakeServer.Held(answer)
        let (store, _) = await store(then: [.held(held), reads])
        let soup = try #require(store.board?.item("n1"))
        let promising = Task { await store.promise(soup, on: day, today: "2026-12-15") }
        await held.sent()
        let during = store.board?.item("n1")
        let clearing = store.clearing
        held.release()
        await promising.value
        return (store, during, clearing)
    }

    // Spec "Promise is one tap": promised for today, the bubble turns maroon where it sits, at the tap. Break: the
    // nudge unchanged for the 2 or 3 seconds the answer takes.
    @Test func aNudgePromisedForTodayTurnsAtTheTap() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, during, _) = try await whileSaving("2026-12-15", .json(.ok, promised), reads: Self.today(promised))
        #expect(during?.kind == .promise)
        #expect(during?.label == "Promise")
        #expect(during?.title == "Bring Noah some soup")
        #expect(store.board?.item("n1")?.promise != nil)
    }

    // Spec: for a later day the nudge leaves Today at the tap, and the all clear waits for the answer. Break: the
    // nudge staying until Today is read again, or the all clear playing over a save that may still fail.
    @Test func aNudgePromisedForALaterDayLeavesAtTheTap() async throws {
        let thursday = Self.soup(kind: "promise", type: nil).replacingOccurrences(of: "2026-12-15", with: "2026-12-17")
        let (store, during, clearing) = try await whileSaving(
            "2026-12-17", .json(.ok, thursday), reads: FakeServer.Answer.offline)
        #expect(during == nil)
        #expect(clearing)
        #expect(!store.clearing)
        #expect(store.board?.item("n1") == nil)
    }

    // Spec: if the save fails, the nudge is back as it was, and Try again changes Today at once again. Break: a promise
    // on Today that the server never made, or the nudge gone.
    @Test(arguments: ["2026-12-15", "2026-12-17"])
    func aPromiseThatCouldntBeSavedPutsTheNudgeBack(_ day: String) async throws {
        let clock = ManualClock()
        let held = FakeServer.Held(.json(.ok, "{}"))
        let (store, _) = await store(clock: clock, then: [.offline, .offline, .offline, .held(held), Self.today("")])
        let before = try #require(store.board?.item("n1"))
        let promising = Task { await store.promise(before, on: day, today: "2026-12-15") }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            #expect(store.board?.item("n1") != before)
            clock.advance(by: .seconds(1))
        }
        await promising.value
        #expect(store.board?.item("n1") == before)
        #expect(store.pill?.kind == .couldntSave)
        let again = Task { await store.tryAgain() }
        await held.sent()
        #expect(store.board?.item("n1") != before)
        held.release()
        await again.value
    }

    // While it saves there's no card to answer, so the bubble doesn't lift. Break (from /code-review): Call it off and
    // Show up now offered, and nothing happening when it's dropped on them.
    @Test func aPromiseStillBeingSavedOffersNothingToDropItOn() async throws {
        let held = FakeServer.Held(.json(.ok, Self.soup(kind: "promise", type: nil)))
        let (store, _) = await store(then: [.held(held), .offline])
        let soup = try #require(store.board?.item("n1"))
        let promising = Task { await store.promise(soup, on: "2026-12-15", today: "2026-12-15") }
        await held.sent()
        #expect(try await Self.actions(on: store) == [])
        held.release()
        await promising.value
        #expect(try await Self.actions(on: store).contains("Call it off"))
    }

    /// What VoiceOver offers on the soup's bubble: the pills it can be dropped on.
    private static func actions(on store: TodayStore) async throws -> [String] {
        let board = try #require(store.board)
        let screen = TodayView(
            board: board, photos: ContactPhotos(), stars: 0, onMenu: {}, onDrop: { _, _ in }, pill: nil)
        var names: [String] = []
        try await VoiceOver.onScreen(screen) { view in
            let label = { VoiceOver.read(in: view).first { $0.contains("Bring Noah some soup") } }
            #expect(await eventually { label() != nil })
            let bubble = try await VoiceOver.find(try #require(label()), in: view)
            names = bubble.accessibilityCustomActions?.map(\.name) ?? []
        }
        return names
    }

    /// Changes the soup's words on its sheet, closes it and promises it for today.
    private func changeThenPromise(_ store: TodayStore) async throws {
        let soup = try #require(store.board?.item("n1"))
        let edits = store.editing(
            "n1", promise: false,
            from: .init(
                text: "Bring Noah some soup", details: "Chicken broth", countsAs: .help, day: "2026-12-15", time: nil,
                place: "", friendIds: ["noah"]))
        var mine = edits.shown
        mine.text = "Bring Noah soup and bread"
        edits.change(mine)
        edits.close()
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
    }

    // Words the server refused go back on the sheet, so the promise has the words it keeps. Break (from /code-review):
    // the refused words sent again, in the promise.
    @Test func wordsTheServerRefusedArentPromised() async throws {
        let promised = Self.soup(kind: "promise", type: nil)
        let (store, transport) = await store(then: [
            .json(.badRequest, #"{"error":"bad_request"}"#), Self.today(Self.soup()), .json(.ok, promised),
            Self.today(promised),
        ])
        try await changeThenPromise(store)
        let sent = try #require(
            zip(transport.requests, transport.bodies).first { $0.0.path == "/v1/bubbles/n1/promise" }?.1)
        #expect(sent.contains("Bring Noah some soup"))
        #expect(!sent.contains("bread"))
    }

    // A change that was saved, with an answer the phone couldn't read, is looked up on Today as the server has it.
    // Break (from /code-review): "Couldn't save your change", as the bubble already shows as a promise.
    @Test func aSavedChangeIsFoundWhileItsNudgeIsPromised() async throws {
        let held = FakeServer.Held(.json(.ok, Self.soup(kind: "promise", type: nil)))
        let changed = Self.soup().replacingOccurrences(of: "some soup", with: "soup and bread")
        let (store, _) = await store(then: [.json(.ok, "{}"), Self.today(changed), .held(held), .offline])
        let promising = Task { try await changeThenPromise(store) }
        await held.sent()
        #expect(store.pill == nil)
        held.release()
        try await promising.value
    }

    // The server holds an earlier try's promise for another day than the one tapped, and Today can't be read again:
    // Today shows what the server has. Break (from /code-review): a bubble left with no card, or a promise for today
    // left out.
    @Test(arguments: [("2026-12-15", "2026-12-17"), ("2026-12-17", "2026-12-15")])
    func todayShowsTheDayTheServerHolds(_ tapped: String, _ held: String) async throws {
        let promised = Self.soup(kind: "promise", type: nil).replacingOccurrences(of: "2026-12-15", with: held)
        let (store, _) = await store(then: [.json(.ok, promised), .offline])
        await store.promise(try #require(store.board?.item("n1")), on: tapped, today: "2026-12-15")
        #expect((store.board?.item("n1")?.promise != nil) == (held == "2026-12-15"))
        #expect((store.board?.item("n1") == nil) == (held == "2026-12-17"))
    }

    // Undo gives back the same nudge, even when Today can't be read again. Break (from /code-review): the promise
    // staying on Today, or the nudge gone from it.
    @Test(arguments: ["2026-12-15", "2026-12-17"])
    func undoShowsTheNudgeWhenTodayCantBeRead(_ day: String) async throws {
        let promised = Self.soup(kind: "promise", type: nil).replacingOccurrences(of: "2026-12-15", with: day)
        let (store, _) = await store(then: [
            .json(.ok, Self.withChange(promised)), .offline, .json(.ok, Self.soup()), .offline,
        ])
        let before = try #require(store.board?.item("n1"))
        await store.promise(before, on: day, today: "2026-12-15")
        await store.undo(try #require(store.pill?.undo))
        #expect(store.board?.item("n1") == before)
    }

    // Undone while Today is still being read, the nudge can be promised again. Break (from /code-review): the second tap
    // doing nothing.
    @Test func aNudgeUndoneAtOnceCanBePromisedAgain() async throws {
        let promised = FakeServer.Answer.json(.ok, Self.withChange(Self.soup(kind: "promise", type: nil)))
        let reading = FakeServer.Held(.offline)
        let (store, transport) = await store(then: [
            promised, .held(reading), .json(.ok, Self.soup()), .offline, promised, .offline,
        ])
        let soup = try #require(store.board?.item("n1"))
        let first = Task { await store.promise(soup, on: "2026-12-15", today: "2026-12-15") }
        await reading.sent()
        await store.undo(try #require(store.pill?.undo))
        await store.promise(soup, on: "2026-12-15", today: "2026-12-15")
        #expect(transport.requests.filter { $0.path == "/v1/bubbles/n1/promise" }.count == 2)
        reading.release()
        await first.value
    }

    // Try again while a newer tap is still being saved sends nothing more. Break (from /code-review): its answer turning
    // the bubble back into a nudge under the tap still out.
    @Test func tryAgainLeavesATapStillBeingSaved() async throws {
        let clock = ManualClock()
        let held = FakeServer.Held(.json(.ok, Self.soup(kind: "promise", type: nil)))
        let (store, _) = await store(
            clock: clock,
            then: [
                .offline, .offline, .offline, .held(held), .json(.badRequest, #"{"error":"bad_request"}"#), .offline,
            ])
        let soup = try #require(store.board?.item("n1"))
        let tap = { Task { await store.promise(soup, on: "2026-12-15", today: "2026-12-15") } }
        let failing = tap()
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await failing.value
        let second = tap()
        await held.sent()
        await store.tryAgain()
        #expect(store.board?.item("n1")?.kind == .promise)
        held.release()
        await second.value
    }

    // Undo's time runs from when the promise first goes, and stays there on a resend. Break (from /code-review): time
    // spent saving the sheet's change counted, so Undo missing.
    @Test func undosTimeStartsWhenThePromiseGoes() async throws {
        let (store, _) = await store(then: [])
        let tap = PromiseTap(try #require(store.board?.item("n1")), day: "2026-12-15", edits: nil)
        let goes = ContinuousClock.now
        _ = tap.send()
        let sentAt = tap.sentAt
        _ = tap.send()
        #expect(sentAt >= goes && tap.sentAt == sentAt)
    }

    // A sheet a drop opens waits for the bubble to float home; if Today, read again meanwhile, no longer has it, nothing
    // opens. Break: an empty sheet over Today.
    @Test func aDropOpensNothingForABubbleThatsGone() async throws {
        let (store, _) = await store(then: [Self.today("")])
        store.openAfterDrop(.nudge("n1"), for: "n1")
        #expect(store.sheet?.id == "nudge-n1")
        store.sheet = nil
        await store.load()
        store.openAfterDrop(.nudge("n1"), for: "n1")
        #expect(store.sheet == nil)
    }

    // The pill's day words: today, tomorrow, the week ahead by weekday, then the date. Break: "Promised for Tue 15" for
    // today, or a bare weekday for a day weeks away.
    @Test func thePillSaysTheDayPlainly() {
        let today = "2026-12-15"
        #expect(TodayStore.promisedFor("2026-12-15", today: today) == "today")
        #expect(TodayStore.promisedFor("2026-12-16", today: today) == "tomorrow")
        #expect(TodayStore.promisedFor("2026-12-18", today: today) == "Fri 18")
        #expect(TodayStore.promisedFor("2026-12-28", today: today) == "Mon, Dec 28")
    }
}

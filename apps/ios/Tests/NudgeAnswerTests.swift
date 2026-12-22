import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Answering a nudge on Today (spec F6, specs/006-nudges): Did it keeps it, Not today sends a rhythm nudge to tomorrow,
/// and each leaves the board at once with Undo, the same as a promise's answers.
@MainActor struct NudgeAnswerTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// One rhythm nudge for Noah, "Ask how the week went", counting as a call, worth 40 stars.
    private static let nudge =
        #"{"id":"n1","kind":"nudge","nudgeType":"rhythm","text":"Ask how the week went","#
        + #""shortSentence":"Ask Noah how the week went","details":"","#
        + #""countsAs":"call","stars":40,"day":null,"time":null,"state":"open","label":"Rhythm · due today","#
        + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
        + #""makesUpForBubbleId":null,"friends":[{"id":"noah","shortName":"Noah","state":"open","doneOn":null}]}"#

    /// Today with the nudge on it.
    private static func today(_ open: Bool = true) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-13","name":"Sun","bubbles":[\#(open ? nudge : "")],"#
                + #""friends":[],"done":0,"total":1}]}"#)
    }

    /// Nothing today, and the nudge tomorrow.
    private static let tomorrow = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-13","name":"Sun","bubbles":[],"#
            + #""friends":[],"done":0,"total":0},{"date":"2026-12-14","name":"Mon","bubbles":[\#(nudge)],"#
            + #""friends":[],"done":0,"total":1}]}"#)

    private func store(
        first: FakeServer.Answer = today(), then answers: [FakeServer.Answer]
    ) async -> (TodayStore, FakeServer) {
        let transport = FakeServer([first] + answers)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        return (store, transport)
    }

    /// The nudge as the board has it, answered as Today's drop does.
    private func nudge(_ store: TodayStore) throws -> PromiseItem {
        let item = try #require(store.board?.days.first?.open.first)
        return try #require(item.answering(on: "2026-12-13"))
    }

    // Break: a nudge has no promise card, so if answering it needs one, dropping a nudge on Did it does nothing and
    // sends nothing (the drop's first try). Kept, it earns its stars and shows the done pill in its kind's words.
    @Test func didItOnANudgeKeepsIt() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble("done")),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"#
                + #""changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)
        let (store, transport) = await store(then: [kept, Self.today(false)])
        await store.keep(try nudge(store))
        #expect(transport.requests.map(\.path).contains("/v1/bubbles/n1/done"))
        #expect(store.pill?.kind == .done(.call, "Noah", stars: 40, keptYourWord: 0))
        #expect(store.board?.days.first?.open.isEmpty == true)
    }

    // Break: the server's "friend_today" dropped, so a done that added nothing shows a bare pill with no reason
    // (Tim, 2026-12-15: "Already got stars for Noah today").
    @Test func noStarsAddedSaysWhy() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble("done")),"stars":{"kind":0,"keptYourWord":0,"noneBecause":"friend_today"},"#
                + #""starTotal":40,"changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)
        let (store, _) = await store(then: [kept, Self.today(false)])
        await store.keep(try nudge(store))
        #expect(
            store.pill?.kind
                == .done(.call, "Noah", stars: 0, keptYourWord: 0, noStars: "Already got stars for Noah today"))
    }

    // Break: a promise to yourself past the 30-a-day cap told it was "already earned", though it never was done before
    // (the server's yourself_today covers the cap and the same words twice).
    @Test func eachReasonHasTrueWords() {
        #expect(
            TodayStore.noStars("friend_today", names: "Sam and Priya") == "Already got stars for Sam and Priya today")
        #expect(TodayStore.noStars("yourself_today", names: "") == "No more stars for this today")
        #expect(TodayStore.noStars("week_full", names: "Noah") == "Full week of stars")
        #expect(TodayStore.noStars(nil, names: "Noah") == nil)
    }

    // Break (CodeRabbit on #279): kept early from tomorrow's board, the done moment looks for its stars on today's
    // board only, finds none, and plays with 0, so no stars fly.
    @Test func keptFromAnotherDayItPlaysWithItsStars() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble("done")),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"#
                + #""changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)
        let (store, _) = await store(first: Self.tomorrow, then: [kept, Self.tomorrow])
        let item = try #require(store.board?.days.last?.open.first)
        await store.keep(try #require(item.answering(on: "2026-12-14")))
        #expect(store.moment?.kind == .done(stars: 40))
    }

    // Break: Not today sent to the wrong endpoint, the nudge staying on the board, or no Undo with the change's id.
    @Test func notTodayLeavesTheBoardWithUndo() async throws {
        let answered = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble("open")),"changeId":"change-2"}"#)
        let (store, transport) = await store(then: [answered, Self.today(false)])
        await store.notToday(try nudge(store))
        #expect(transport.requests.map(\.path).contains("/v1/bubbles/n1/not-today"))
        #expect(store.pill?.kind == .note("Not today · back tomorrow", detail: "Ask how the week went"))
        #expect(store.pill?.undo == TodayStore.Undo(bubbleId: "n1", changeId: "change-2"))
        #expect(store.board?.days.first?.open.isEmpty == true)
    }

    /// Today with the nudge on it, and tomorrow with Sam's promise; or, as the server has it after Not today, both on
    /// tomorrow, with Sam and Noah in its pill.
    private static func twoDays(sent: Bool) -> FakeServer.Answer {
        let promise =
            #"{"id":"w1","kind":"promise","nudgeType":null,"text":"Dinner","details":"","countsAs":"meet_up","#
            + #""stars":80,"day":"2026-12-14","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
            + #""friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}]}"#
        let sam = #"{"id":"sam","name":"Sam","count":1}"#
        let noah = #"{"id":"noah","name":"Noah","count":1}"#
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":["#
                + #"{"date":"2026-12-13","name":"Sun","bubbles":[\#(sent ? "" : nudge)],"#
                + #""friends":[\#(sent ? "" : noah)],"done":0,"total":\#(sent ? 0 : 1)},"#
                + #"{"date":"2026-12-14","name":"Mon","bubbles":[\#(promise)\#(sent ? "," + nudge : "")],"#
                + #""friends":[\#(sam)\#(sent ? "," + noah : "")],"done":0,"total":\#(sent ? 2 : 1)}]}"#)
    }

    // Tim, 2026-12-22: after Not today the nudge is on tomorrow's board and Noah's photo in tomorrow's pill at once,
    // not only once Today is read again; and the read's own copy doesn't add it twice. Break: the sent nudge hidden
    // from every day while it saves (tomorrow's board and pill without it), or added on top of the server's.
    @Test func notTodayIsOnTomorrowWithItsFriendAtOnce() async throws {
        let answered = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble("open")),"changeId":"change-2"}"#)
        let held = FakeServer.Held(answered)
        let (store, _) = await store(first: Self.twoDays(sent: false), then: [.held(held), Self.twoDays(sent: true)])
        let sending = Task { await store.notToday(try nudge(store)) }
        await held.sent()

        let tomorrow = { () -> (open: [String], faces: [String], total: Int)? in
            store.board?.days.last.map { day in
                (day.open.map(\.id), day.faces.map { "\($0.name) \($0.count)" }, day.total)
            }
        }
        #expect(store.board?.days.first?.open.isEmpty == true)
        #expect(tomorrow()?.open == ["w1", "n1"])
        #expect(tomorrow()?.faces == ["Sam 1", "Noah 1"])
        #expect(tomorrow()?.total == 2)
        // So Today floats it into tomorrow's pill as it leaves, rather than swelling away.
        #expect(store.isSentAway("n1"))

        held.release()
        try await sending.value
        #expect(tomorrow()?.open == ["w1", "n1"])
        #expect(tomorrow()?.faces == ["Sam 1", "Noah 1"])
    }

    // Break: a Not today the server refuses left on tomorrow's board (or in its pill) instead of back on today.
    @Test func aRefusedNotTodayStaysOnToday() async throws {
        let refused = FakeServer.Answer.json(.conflict, #"{"error":"due_today"}"#)
        let (store, _) = await store(first: Self.twoDays(sent: false), then: [refused, Self.twoDays(sent: false)])
        await store.notToday(try nudge(store))
        #expect(store.board?.days.first?.open.map(\.id) == ["n1"])
        #expect(store.board?.days.last?.open.map(\.id) == ["w1"])
        #expect(store.board?.days.last?.faces.map(\.name) == ["Sam"])
    }

    // /code-review: a Not today that couldn't get through, then Did it on the same nudge. Break: the failed send
    // remembered, so the nudge jumps onto tomorrow's board (and Noah into its pill) while Did it saves.
    @Test func aNotTodayThatFailedSendsNothingToTomorrowLater() async throws {
        let kept = FakeServer.Answer.json(
            .ok,
            #"{"bubble":\#(Self.bubble("done")),"stars":{"kind":40,"keptYourWord":0},"starTotal":40,"#
                + #""changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)
        let held = FakeServer.Held(kept)
        let clock = ManualClock()
        let transport = FakeServer([Self.twoDays(sent: false), .offline, .offline, .offline, .held(held)])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: clock, retryPause: .seconds(1))
        await store.load()
        let sending = Task { await store.notToday(try nudge(store)) }
        for _ in 0..<2 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        try await sending.value
        #expect(store.board?.days.first?.open.map(\.id) == ["n1"])
        #expect(!store.isSentAway("n1"))

        let keeping = Task { await store.keep(try nudge(store)) }
        await held.sent()
        #expect(store.board?.days.last?.open.map(\.id) == ["w1"])
        #expect(store.board?.days.last?.faces.map(\.name) == ["Sam"])
        transport.then(Self.twoDays(sent: false))
        held.release()
        try await keeping.value
    }

    // /code-review: Not today saved, then another answer on the nudge, now on tomorrow's board, that the server
    // refuses. Break: the refused answer forgets the nudge was sent, so it leaves tomorrow's board and Noah its pill
    // until Today is read again, though the server has it there.
    @Test func anotherAnswerThatFailsLeavesTheSentNudgeOnTomorrow() async throws {
        let sent = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble("open")),"changeId":"change-2"}"#)
        let refused = FakeServer.Answer.json(.conflict, #"{"error":"not_open"}"#)
        let firstRead = FakeServer.Held(Self.twoDays(sent: true))
        let secondRead = FakeServer.Held(Self.twoDays(sent: true))
        let (store, _) = await store(
            first: Self.twoDays(sent: false), then: [sent, .held(firstRead), refused, .held(secondRead)])
        let item = try nudge(store)
        let sending = Task { await store.notToday(item) }
        await firstRead.sent()

        let keeping = Task { await store.keep(item) }
        await secondRead.sent()
        #expect(store.board?.days.last?.open.map(\.id) == ["w1", "n1"])
        #expect(store.board?.days.last?.faces.map(\.name) == ["Sam", "Noah"])
        firstRead.release()
        secondRead.release()
        await sending.value
        await keeping.value
    }

    // Tim, 2026-12-22: a bubble sent to tomorrow floats into tomorrow's pill, and its friend's photo joins the pill as
    // it lands. Break: the photo already there while the bubble is on its way, or a friend with another bubble that
    // day dropped from the pill meanwhile.
    @Test func aPillWaitsForTheBubbleFloatingIntoIt() {
        let faces = [StripFace(name: "Sam"), StripFace(name: "Noah", count: 2), StripFace(name: "Priya")]
        let waiting = TodayView.faces(faces, without: ["Priya", "Noah"])
        #expect(waiting.map(\.name) == ["Sam", "Noah"])
        #expect(waiting.map(\.count) == [1, 1])
    }

    // Break (Claude on #777): answering a nudge drops the server's line, so "I can't make it" on a rhythm nudge for
    // Noah says "Called off · Ask how the week went", with no name, and so do the sheets' eyebrows.
    @Test func callingOffANudgeShowsTheServersLine() async throws {
        let calledOff = FakeServer.Answer.json(.ok, #"{"bubble":\#(Self.bubble("cancelled")),"changeId":"change-3"}"#)
        let (store, _) = await store(then: [calledOff, Self.today(false)])
        #expect(await store.callOff(try nudge(store), onItsDay: true))
        #expect(store.pill?.kind == .note("Called off", detail: "Ask Noah how the week went"))
    }

    // specs/006-nudges: Not today is refused on the nudge's due day. Break: the refusal leaves the nudge off the board,
    // or says nothing about why.
    @Test func notTodayOnItsDueDaySaysWhy() async throws {
        let refused = FakeServer.Answer.json(.conflict, #"{"error":"due_today"}"#)
        let (store, _) = await store(then: [refused, Self.today()])
        await store.notToday(try nudge(store))
        #expect(store.pill?.kind == .note("Couldn't save that", detail: "It's due today, so it can't wait."))
        #expect(store.board?.days.first?.open.map(\.id) == ["n1"])
    }

    private static func bubble(_ state: String) -> String {
        #"{"id":"n1","kind":"nudge","nudgeType":"rhythm","text":"Ask how the week went","details":"","countsAs":"call","#
            + #""stars":40,"day":"2026-12-13","time":null,"state":"\#(state)","label":"Rhythm","line":null,"#
            + #""place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
            + #""friends":[]}"#
    }
}

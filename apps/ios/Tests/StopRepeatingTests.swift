import Foundation
import Testing

@testable import Nudge

/// Stopping a promise that repeats (specs/016-repeats, rules 6 and 8): Gym with Priya, every Tuesday, open today
/// (Dec 22) and next week.
@MainActor struct StopRepeatingTests {
    static func gym(_ id: String, _ day: String) -> String {
        #"{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Gym","details":"","countsAs":"meet_up","#
            + #""sentence":"Gym with Priya","shortSentence":"Gym with Priya","stars":80,"day":"\#(day)","time":"18:00","#
            + #""state":"open","label":"Promise · 6 PM","line":null,"place":null,"firstDay":"\#(day)","#
            + #""keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friend":null,"#
            + #""repeat":{"words":"Every Tue","regularId":"r1"},"#
            + #""friends":[{"id":"priya","shortName":"Priya","state":"open","doneOn":null}]}"#
    }

    static func today(
        _ bubbles: [String], later: [String] = [], days: (String, String) = ("2026-12-22", "2026-12-28")
    ) -> FakeServer.Answer {
        let days = [(days.0, "Tue", bubbles), (days.1, "Mon", later)].map { date, name, bubbles in
            #"{"date":"\#(date)","name":"\#(name)","bubbles":[\#(bubbles.joined(separator: ","))],"friends":[],"#
                + #""done":0,"total":\#(bubbles.count)}"#
        }
        return .json(
            .ok, #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(days.joined(separator: ","))]}"#)
    }

    static let stopped = FakeServer.Answer.json(.ok, regular)
    static let regular =
        #"{"regular":{"id":"r1","friendIds":["priya"],"text":"Gym","details":"","countsAs":"meet_up","place":null,"#
        + #""time":"18:00","repeat":{"every":"week","interval":1,"weekdays":[2],"startsOn":"2026-12-22"},"#
        + #""words":"Every Tue","next":null,"remind":{"on":true,"pings":null},"endedAt":"2026-12-22T17:00:00Z","#
        + #""recent":null},"dates":[]}"#

    /// A store showing `first`, then answering with `answers`.
    static func store(
        _ first: FakeServer.Answer, then answers: [FakeServer.Answer], clock: ManualClock = ManualClock()
    ) async -> (TodayStore, FakeServer) {
        let server = FakeServer([first] + answers)
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), clock: clock, retryPause: .zero)
        await store.load()
        return (store, server)
    }

    private func posts(_ server: FakeServer) -> [String] {
        server.requests.filter { $0.method == .post }.compactMap(\.path)
    }

    // Rule 8: Stop repeating ends the repeat, says that today's stays, and Undo starts the repeat again. Break: Undo
    // sent as a bubble's, which the server has nothing to undo for, or today's bubble gone from the board.
    @Test func stoppingFromTodaysCardKeepsTodaysAndUndoes() async throws {
        let gym = Self.gym("p1", "2026-12-22")
        let (store, server) = await Self.store(
            Self.today([gym]), then: [Self.stopped, Self.today([gym]), Self.stopped, Self.today([gym])])
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        await store.stopRepeating(promise)
        #expect(store.pill?.kind == .note("Stopped repeating", detail: "Today's promise stays"))
        #expect(store.board?.days.first?.open.map(\.id) == ["p1"])
        await store.undo(try #require(store.pill?.undo))
        #expect(posts(server) == ["/v1/regulars/r1/end", "/v1/regulars/r1/undo"])
    }

    // Rule 8: a later date goes with the repeat, at once. Break: Monday's still on Today's strip after stopping, or
    // the message promising that today's stays when there is none.
    @Test func stoppingFromALaterDateTakesItToo() async throws {
        let (store, _) = await Self.store(
            Self.today([], later: [Self.gym("p2", "2026-12-28")]), then: [Self.stopped, .offline, .offline])
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        #expect(!store.todayStays(promise))
        await store.stopRepeating(promise)
        #expect(store.board?.days.last?.open.isEmpty == true)
        #expect(store.pill?.kind == .note("Stopped repeating", detail: "Gym with Priya"))
    }

    // A stop that couldn't be saved still waits for Try again after the promise itself is answered. Break: both known
    // by the promise's id, so calling it off drops the stop and the repeat goes on unsaid.
    @Test func aStopThatCouldntSaveOutlivesAnAnswerToThePromise() async throws {
        let gym = Self.gym("p2", "2026-12-28")
        let (store, server) = await Self.store(
            Self.today([], later: [gym]),
            then: [
                .offline, .offline, .offline,
                .json(.ok, #"{"bubble":\#(gym),"changeId":"c1","askToEnd":false}"#), Self.today([]),
                Self.stopped, Self.today([]),
            ])
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        await store.stopRepeating(promise)
        #expect(store.pill?.kind == .couldntSave)
        await store.callOff(promise, onItsDay: false)
        await store.tryAgain()
        #expect(posts(server).suffix(2) == ["/v1/bubbles/p2/call-off", "/v1/regulars/r1/end"])
    }

    // Rule 6: the second skip in a row asks to stop the repeat, once Undo is gone; any other asks "Still want to?".
    // Break: the server's `askToEnd` not read, asked after every skip, or the question over Undo.
    @Test(arguments: [("true", "stop-repeating-p2"), ("false", "still-p2")])
    func theSecondSkipInARowAsksToStop(askToEnd: String, sheet: String) async throws {
        let gym = Self.gym("p2", "2026-12-28")
        let clock = ManualClock()
        let (store, _) = await Self.store(
            Self.today([], later: [gym]),
            then: [
                .json(.ok, #"{"bubble":\#(gym),"changeId":"c1","askToEnd":\#(askToEnd)}"#), Self.today([]),
            ], clock: clock)
        let promise = try #require(store.board?.days.last?.open.first?.promise)
        await store.callOff(promise, onItsDay: false)
        #expect(store.pill?.undo != nil)
        #expect((store.sheet == nil) == (askToEnd == "true"))
        try await clock.until { store.sheet != nil }
        #expect(store.sheet?.id == sheet)
    }

    // Undone, it isn't two in a row any more; and a question never opens over what you opened meanwhile. Break: asked to
    // stop a repeat you put back, or the sheet over the chat you're typing in or a friend's page.
    @Test(arguments: ["undo", "chat", "friend"]) func itDoesntAskAfterUndoOrOverWhatYouOpened(_ then: String)
        async throws
    {
        let gym = Self.gym("p2", "2026-12-28")
        let clock = ManualClock()
        let (store, _) = await Self.store(
            Self.today([], later: [gym]),
            then: [
                .json(.ok, #"{"bubble":\#(gym),"changeId":"c1","askToEnd":true}"#), Self.today([]), .json(.ok, gym),
                Self.today([], later: [gym]),
            ], clock: clock)
        await store.callOff(try #require(store.board?.days.last?.open.first?.promise), onItsDay: false)
        switch then {
        case "undo": await store.undo(try #require(store.pill?.undo))
        case "chat": store.covered = true
        default: store.friendPage = "noah"
        }
        // Long past Undo's 6 s, with time for what's waiting on them to open.
        for _ in 0..<10 {
            clock.advance(by: .seconds(1))
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.sheet == nil)
    }

    // Today's called off, and it's the second in a row: nothing stays today. Break: "Today's promise stays" about the
    // promise just called off, because its day is today.
    @Test func todaysJustCalledOffDoesntStay() async throws {
        let gym = Self.gym("p1", "2026-12-22")
        let clock = ManualClock()
        let (store, _) = await Self.store(
            Self.today([gym]),
            then: [
                .json(.ok, #"{"bubble":\#(gym),"changeId":"c1","askToEnd":true}"#), Self.today([]), Self.stopped,
                Self.today([]),
            ], clock: clock)
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        await store.callOff(promise, onItsDay: true)
        try await clock.until { store.sheet != nil }
        #expect(store.sheet?.id == "stop-repeating-p1")
        #expect(!store.todayStays(promise))
        await store.stopRepeating(promise)
        #expect(store.pill?.kind == .note("Stopped repeating", detail: "Gym with Priya"))
    }

    // The approved question's words (frame 11), in the server's words for how it repeats (rules/repeats.ts, `wordsOf`).
    // Break: "The Mon, Wed, Fris after it go", or today's named when there's none.
    @Test func theQuestionSaysWhatGoes() {
        let end = ", and nothing counts against you."
        #expect(
            StopRepeatingSheet.message("Every Tue", todayStays: true)
                == "Today's promise stays. The Tuesdays after it go" + end)
        #expect(StopRepeatingSheet.message("Every Wed", todayStays: false) == "The Wednesdays after today go" + end)
        for words in ["Every day", "Weekdays", "Mon, Wed, Fri", "Every 2 weeks on Tue", "Every month on the 5th"] {
            #expect(
                StopRepeatingSheet.message(words, todayStays: true)
                    == "Today's promise stays. The ones after it go" + end)
        }
    }
}

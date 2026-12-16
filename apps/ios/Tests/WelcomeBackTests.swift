import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Welcome back (specs/007-hold-drop, "What you can do" 3; frame `Show up · C · welcome back`): back in Nudge the same
/// Nudge day after Show up now sent you to Messages, a call or Directions, it asks how it went; another day it asks
/// nothing.
@MainActor struct WelcomeBackTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// Today with "Call Sam and Priya", a promise for both.
    private static let today = FakeServer.Answer.json(
        .ok,
        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-16","name":"Wed","bubbles":[{"id":"p1","#
            + #""kind":"promise","nudgeType":null,"text":"Call Sam and Priya","details":"","countsAs":"call","#
            + #""stars":20,"day":"2026-12-16","time":null,"state":"open","label":"Promise","line":null,"place":null,"#
            + #""firstDay":"2026-12-16","keptYourWord":true,"bonusStars":0,"makesUpForBubbleId":null,"friends":["#
            + #"{"id":"sam","shortName":"Sam","state":"open","doneOn":null},"#
            + #"{"id":"priya","shortName":"Priya","state":"open","doneOn":null}],"friend":null}]"#
            + #","friends":[],"done":0,"total":1}]}"#)

    /// A store showing Today, with its own memory of the waiting Show up now; `reads` more reads of Today answer the
    /// same.
    private func store(reads: Int = 0) async throws -> TodayStore {
        let defaults = try #require(UserDefaults(suiteName: "WelcomeBackTests-\(UUID().uuidString)"))
        let answers = Array(repeating: Self.today, count: reads + 1)
        let store = TodayStore(
            api: APIClient.make(config: config, transport: FakeServer(answers), accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1), showUps: ShowUpMemory(defaults: defaults))
        await store.load()
        return store
    }

    /// 16 December 2026 at `hour`:`minute` on the phone's clock (17 December for hours from 24).
    private static func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let midnight = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16))!
        return midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    /// Calls Priya from Show up now at `started`, leaves Nudge for the call, and comes back at `back`.
    private func callPriya(_ store: TodayStore, started: Date, back: Date) {
        store.sheet = .showUp("p1")
        store.leftForShowUp("p1", friendIds: ["priya"], now: started)
        store.wentAway()
        store.askWelcomeBack(now: back)
    }

    /// Break: welcome back not opening after a call, or "We talked" finishing Sam's part of a call only Priya got
    /// (spec: "done covers only those friends").
    @Test func backFromTheCallItAsksAboutWhoWasCalled() async throws {
        let store = try await store()
        callPriya(store, started: Self.at(14), back: Self.at(14, 20))
        #expect(store.sheet?.id == "welcome-back-p1")
        guard case .welcomeBack(let waiting)? = store.sheet else { return }
        #expect(waiting.friendIds == ["priya"])
    }

    /// Break: a Show up now started at 1 AM and answered at 4 AM asking how it went, when 3 AM began a new Nudge day
    /// (spec F6: "started at 1 AM and back at 4 AM, nothing is asked"); or one started at 11 PM and back at 1 AM, the
    /// same Nudge day, asking nothing.
    @Test func itAsksOnlyTheSameNudgeDay() async throws {
        let late = try await store()
        callPriya(late, started: Self.at(25), back: Self.at(28))
        #expect(late.sheet?.id == "show-up-p1")
        let acrossMidnight = try await store()
        callPriya(acrossMidnight, started: Self.at(23), back: Self.at(25))
        #expect(acrossMidnight.sheet?.id == "welcome-back-p1")
    }

    /// Break: welcome back asking a second time after it was answered (or swiped away), or after a call cancelled at
    /// "Call Priya?" and Show up now closed, the next time Nudge is left for something else.
    @Test func itAsksOnceAndOnlyAfterLeavingFromShowUpNow() async throws {
        let answered = try await store()
        callPriya(answered, started: Self.at(14), back: Self.at(14, 20))
        answered.sheet = nil
        answered.wentAway()
        answered.askWelcomeBack(now: Self.at(15))
        #expect(answered.sheet?.id == nil)

        let cancelled = try await store()
        cancelled.sheet = .showUp("p1")
        cancelled.leftForShowUp("p1", friendIds: ["priya"], now: Self.at(14))
        cancelled.sheet = nil
        cancelled.wentAway()
        cancelled.askWelcomeBack(now: Self.at(15))
        #expect(cancelled.sheet?.id == nil)
    }

    /// Break: a call cancelled at "Call Priya?" with Show up now left open, then Nudge left later for something else,
    /// asking how the call went: We talked would give stars for a call that never happened (Claude Code Review, #435).
    @Test func aCancelledCallAsksNothingLater() async throws {
        let store = try await store()
        store.sheet = .showUp("p1")
        store.leftForShowUp("p1", friendIds: ["priya"], now: Self.at(14))
        store.cameBack(now: Self.at(14))
        store.wentAway()
        store.cameBack(now: Self.at(14, 30))
        #expect(store.sheet?.id == "show-up-p1")
    }

    /// Break: welcome back popping up in the middle of using Nudge, with no return from anywhere, when a save reads
    /// Today again after the return found another sheet open (from /code-review).
    @Test func itNeverOpensWithoutAReturn() async throws {
        let store = try await store(reads: 1)
        store.sheet = .showUp("p1")
        store.leftForShowUp("p1", friendIds: ["priya"], now: .now)
        store.wentAway()
        store.sheet = .nudge("n1")
        store.askWelcomeBack(now: .now)
        #expect(store.sheet?.id == "nudge-n1")
        store.sheet = nil
        await store.load()
        #expect(store.sheet?.id == nil)
    }

    /// Break: the sheet saying "him" or "her" (the app doesn't know), or "stays open today" about a nudge or a promise
    /// on a later day (frame: "A missed call doesn't count; the promise stays open today", in docs/copy.md's words).
    @Test func theWords() throws {
        let friends = [
            TodayBoard.Friend(id: "sam", shortName: "Sam", contactId: nil),
            TodayBoard.Friend(id: "priya", shortName: "Priya", contactId: nil),
        ]
        func words(_ kind: CountsAs, promise: Bool = true, day: String = "2026-12-16", only: [String]? = nil)
            -> WelcomeBackWords
        {
            let card = PromiseItem(
                id: "b", text: "Catch up", details: "", countsAs: kind, day: day, time: nil, place: nil,
                keptYourWord: true, state: "open",
                friends: friends.map { .init(id: $0.id, shortName: $0.shortName, contactId: nil, state: "open") })
            let item = TodayBoard.Item(
                id: "b", kind: promise ? .promise : .justInTime, label: "Promise", title: "Catch up", line: nil,
                stars: 20, countsAs: kind, friends: friends, promise: promise ? card : nil)
            return WelcomeBackWords(
                showUp: ShowUp(item: item, answering: card), today: "2026-12-16", friendIds: only)
        }
        let call = words(.call, only: ["priya"])
        #expect(call.question == "How did it go with Priya?")
        #expect(call.notReached == "Didn't reach Priya")
        #expect(call.foot == "No answer? The promise stays open today")
        #expect(words(.call, promise: false).foot == "No answer? It stays on Today")
        #expect(words(.meetUp, day: "2026-12-19").foot == "Not yet? The promise stays on Today")
        #expect(words(.meetUp).question == "How did it go with Sam & Priya?")
    }
}

import Foundation
import Testing

@testable import Nudge

/// ＋ Promise opens on the day you're looking at (Tim, 2026-12-15: "the app should automatically detect if you're on a
/// different day and default the promise to that day"): Today's strip on Thu, a new promise is for Thu.
@MainActor struct NewPromiseDayTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(hasFriends: Bool = true) async -> TodayStore {
        let days = ["2026-12-15", "2026-12-16", "2026-12-17"].map {
            #"{"date":"\#($0)","name":"Day","bubbles":[],"friends":[],"done":0,"total":0}"#
        }
        let transport = FakeServer([
            .json(.ok, #"{"hasFriends":\#(hasFriends),"rerollsPaused":false,"days":[\#(days.joined(separator: ","))]}"#)
        ])
        let store = TodayStore(
            api: APIClient.make(config: config, transport: transport, accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        return store
    }

    private func day(_ sheet: TodaySheet?) -> String?? {
        if case .card(.new(_, _, let day, _)) = sheet { return .some(day) }
        return nil
    }

    // Strip on Thu, Today showing: the new promise is for Thu. Break: today, the phone's date, or nothing opening.
    @Test func plusOpensOnTheDayTheStripShows() async {
        let store = await store()
        store.shownDay = "2026-12-17"
        store.newPromise(onToday: true)
        #expect(day(store.sheet) == .some("2026-12-17"))
    }

    // On another tab, or with the strip on today, it's today (nil: the card's own today). A day no longer on the board
    // (a new day came) isn't used either. Break: Coming up's ＋ opening on a day you can't see.
    @Test func otherwiseItsToday() async {
        let store = await store()
        store.shownDay = "2026-12-17"
        store.newPromise(onToday: false)
        #expect(day(store.sheet) == .some(nil))
        store.shownDay = nil
        store.newPromise(onToday: true)
        #expect(day(store.sheet) == .some(nil))
        store.shownDay = "2026-12-14"
        store.newPromise(onToday: true)
        #expect(day(store.sheet) == .some(nil))
    }

    // Today showing its empty screen (no friends, nothing open) shows today, whatever day the strip was on before.
    // Break: ＋ Promise on Thu from a screen that says today (from CodeRabbit).
    @Test func theEmptyScreenIsToday() async {
        let store = await store(hasFriends: false)
        store.shownDay = "2026-12-17"
        store.newPromise(onToday: true)
        #expect(day(store.sheet) == .some(nil))
    }
}

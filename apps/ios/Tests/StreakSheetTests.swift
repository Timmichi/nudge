import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The streak sheet's month (main spec F7, "Streak"): a flame on each day that added one, a dot on a quiet day, the
/// date alone on a missed one with why, nothing on a day not settled yet; and the 1st under its weekday.
@MainActor struct StreakSheetTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func read(_ json: String, transport: FakeServer? = nil) async throws -> StreakRead {
        try #require(
            await StreakRead.load(
                from: APIClient.make(
                    config: config, transport: transport ?? FakeServer([.json(.ok, json)]), accessToken: { realToken }),
                today: "2026-12-15"))
    }

    // The sheet asks for the month it draws: the one today's board is in. Break: no month sent, so the server's own
    // month comes back, and an app open across 3 AM on the 1st draws November with December's days.
    @Test func itAsksForTheMonthItDraws() async throws {
        let transport = FakeServer([
            .json(.ok, #"{"days":0,"best":0,"daysShowedUp":0,"nextMilestone":3,"month":[]}"#)
        ])
        _ = try await read("", transport: transport)
        #expect(transport.requests.first?.path == "/v1/streak?month=2026-12")
    }

    // GET /v1/streak's rows become the month's days, and a missed day says why in the main spec's words ("Tue ·
    // missed · 'Bring Noah some soup' wasn't answered", "Wed · missed · broke Basketball with Sam"). Break: a result
    // read as another, or the why lost.
    @Test func eachSettledDayShowsItsResultAndAMissedDaySaysWhy() async throws {
        let read = try await read(
            #"{"days":4,"best":41,"daysShowedUp":212,"nextMilestone":7,"month":["#
                + #"{"day":"2026-12-07","result":"showed_up","leftOpen":[]},"#
                + #"{"day":"2026-12-08","result":"missed","leftOpen":[{"title":"Bring Noah some soup","how":"unanswered"},"#
                + #"{"title":"Basketball with Sam","how":"broken"}]},"#
                + #"{"day":"2026-12-09","result":"quiet","leftOpen":[]}]}"#)
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: 1, month: read.month, why: read.why)
        let day = { (number: Int) in grid.days[number - 1] }
        #expect(day(7).result == .showedUp)
        #expect(day(8).result == .missed)
        #expect(day(8).why == "‘Bring Noah some soup’ wasn’t answered. Broke Basketball with Sam.")
        #expect(day(8).date == "Tue, Dec 8")
        #expect(day(9).result == .quiet)
        // No row: not settled yet (today, and the days after it).
        #expect(day(15).result == .notSettled && day(15).isToday)
        #expect(grid.days.count == 31)
        #expect(read.best == 41 && read.daysShowedUp == 212 && read.nextMilestone == 7)
    }

    // December 2026 starts on a Tuesday: two places before it with weeks from Sunday, one from Monday. Break: the 1st
    // always in the first column, or the phone's first weekday ignored.
    @Test(arguments: [(1, 2), (2, 1)]) func theFirstSitsUnderItsWeekday(firstWeekday: Int, leading: Int) {
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: firstWeekday, month: [:], why: [:])
        #expect(grid.leading == leading)
    }
}

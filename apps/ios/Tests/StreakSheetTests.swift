import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The flame page's month (specs/008-stars-streak, "Screens"): a flame on each day it grew, a pause mark on each day it
/// was paused, the date alone on the day it went out and on days not counted yet; and the 1st under its weekday.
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

    // GET /v1/streak's rows become the month's days. Leo due Tue, Dec 8: the flame grew that day, paused for the next
    // two and went out on Fri, Dec 11. Break: a change read as another, or a day not counted yet drawn as one that grew.
    @Test func eachDayShowsWhatTheFlameDid() async throws {
        let row = { (day: String, change: String, old: String) in
            #"{"day":"2026-12-\#(day)","change":"\#(change)","result":"\#(old)","leftOpen":[]}"#
        }
        let rows = [
            row("08", "grew", "showed_up"), row("09", "paused", "missed"), row("10", "paused", "missed"),
            row("11", "out", "missed"),
        ]
        let read = try await read(
            #"{"days":0,"best":41,"daysShowedUp":0,"nextMilestone":7,"month":[\#(rows.joined(separator: ","))]}"#)
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: 1, month: read.month)
        #expect(grid.days[7...10].map(\.result) == [.grew, .paused, .paused, .out])
        #expect(grid.days[14].result == .notSettled && grid.days[14].isToday)
        #expect(grid.days.count == 31)
        #expect(read.tiles.map { "\($0.label): \($0.value)" } == ["Longest flame: 41 days", "Next milestone: 7 days"])
    }

    // December 2026 starts on a Tuesday: two places before it with weeks from Sunday, one from Monday. Break: the 1st
    // always in the first column, or the phone's first weekday ignored.
    @Test(arguments: [(1, 2), (2, 1)]) func theFirstSitsUnderItsWeekday(firstWeekday: Int, leading: Int) {
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: firstWeekday, month: [:])
        #expect(grid.leading == leading)
    }

    // Break: "1 days".
    @Test func oneDayIsOneDay() { #expect([0, 1, 2].map(StreakRead.days) == ["0 days", "1 day", "2 days"]) }
}

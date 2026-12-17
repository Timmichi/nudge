import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The streak sheet's month (main spec F7, "Streak"): a flame on each day that added one, a dot on a quiet day, the
/// date alone on a missed one with what made it one, nothing on a day not settled yet; and the 1st under its weekday.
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

    // GET /v1/streak's rows become the month's days, and a missed day lists everything that made it one, a line each,
    // in order (Tim, 2026-12-16: a day can be missed for several reasons): a promise you didn't keep, and a thing you
    // didn't answer. Break: a result read as another, a reason lost or merged into one line, or broken and unanswered
    // swapped.
    @Test func eachSettledDayShowsItsResultAndAMissedDayListsEachReason() async throws {
        let read = try await read(
            #"{"days":4,"best":41,"daysShowedUp":212,"nextMilestone":7,"month":["#
                + #"{"day":"2026-12-07","result":"showed_up","leftOpen":[]},"#
                + #"{"day":"2026-12-08","result":"missed","leftOpen":[{"title":"Bring Noah some soup","how":"unanswered"},"#
                + #"{"title":"Basketball with Sam","how":"broken"}]},"#
                + #"{"day":"2026-12-09","result":"quiet","leftOpen":[]}]}"#)
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: 1, month: read.month, left: read.left)
        let day = { (number: Int) in grid.days[number - 1] }
        #expect(day(7).result == .showedUp)
        #expect(day(8).result == .missed)
        #expect(
            day(8).left == [
                .init("Bring Noah some soup", "You didn’t answer it."),
                .init("Basketball with Sam", "You didn’t keep this promise."),
            ])
        #expect(day(7).left.isEmpty)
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
        let grid = StreakRead.grid(today: "2026-12-15", firstWeekday: firstWeekday, month: [:], left: [:])
        #expect(grid.leading == leading)
    }

    // Tim's sheet on Thu Dec 24 (2026-12-16): a flame on the 15th, today cleared with something done for a friend,
    // and the 22nd and 23rd missed in a row. The server counts today in the streak and the total and sends its row
    // once it counts. Break: the header calling the streak a total, a tile calling the total a streak, the month
    // drawing fewer flames than the total, or "1 days".
    @Test func theNumbersAndTheFlamesTellOneStory() async throws {
        let read = try await read(
            #"{"days":1,"best":1,"daysShowedUp":2,"nextMilestone":3,"month":["#
                + #"{"day":"2026-12-15","result":"showed_up","leftOpen":[]},"#
                + #"{"day":"2026-12-22","result":"missed","leftOpen":[{"title":"Text Sam","how":"unanswered"}]},"#
                + #"{"day":"2026-12-23","result":"missed","leftOpen":[{"title":"Bring some soup","how":"broken"}]},"#
                + #"{"day":"2026-12-24","result":"showed_up","leftOpen":[]}]}"#)
        let grid = StreakRead.grid(today: "2026-12-24", firstWeekday: 1, month: read.month, left: read.left)
        #expect(grid.days.filter { $0.result == .showedUp }.count == read.daysShowedUp)
        #expect(grid.days[23].result == .showedUp && grid.days[23].isToday)
        #expect(read.inARow == "day in a row")
        #expect(
            read.tiles.map { "\($0.label): \($0.value)" } == [
                "Best streak: 1 day", "In all: 2 days", "Next milestone: 3 days",
            ])
        #expect(StreakRead.missed(2) == "You missed 2 days")
        #expect(StreakRead.missed(1) == "You missed 1 day")
        #expect(StreakRead.missed(0) == nil)
    }

    // Break: "1 days in a row", or a streak of 0 or 41 called "day".
    @Test(arguments: [(0, "days in a row"), (1, "day in a row"), (41, "days in a row")])
    func theStreakSaysDaysInARow(days: Int, words: String) async throws {
        let read = try await read(
            #"{"days":\#(days),"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[]}"#)
        #expect(read.inARow == words)
    }
}

import NudgeUI
import Testing

@testable import Nudge

/// The days a date of a repeating reminder can't move to, because another of its dates is on them (specs/016-repeats,
/// "Moving a date onto a day that already has a date of the same rule isn't allowed").
@MainActor struct RepeatDaysTests {
    private static let everyTuesday = RepeatPick(every: .week, weekdays: [2])

    // The server's own worked examples (`rules/repeats.test.ts`). Break: every 2 weeks counted from the day it was set
    // instead of its first date, or a short month without its 31st: a day fades that could be picked, and the other way.
    @Test(arguments: [
        (RepeatPick(every: .day, endsOn: "2027-01-05"), "2026-12-30", ["2026-12-29", "2027-01-06"], ["2026-12-30"]),
        (RepeatPick(every: .week, weekdays: [1, 3, 5]), "2026-12-23", ["2026-12-21", "2026-12-24"], ["2026-12-28"]),
        (
            RepeatPick(every: .week, interval: 2, weekdays: [2]), "2026-12-25", ["2027-01-05", "2027-01-13"],
            ["2026-12-29", "2027-01-12"]
        ),
        (
            RepeatPick(every: .month, monthDay: 31), "2027-01-31", ["2027-02-27", "2027-03-30"],
            ["2027-01-31", "2027-02-28", "2027-04-30"]
        ),
    ])
    func whichDaysItComesOn(_ pick: RepeatPick, from startsOn: String, not others: [String], on days: [String]) {
        let dates = PromiseCalls.RepeatDates(time: nil, pick: pick, startsOn: startsOn)
        for day in days { #expect(dates.comesOn(day), "\(day)") }
        for day in others { #expect(!dates.comesOn(day), "\(day)") }
    }

    // One date's own day is never taken, and one moved off its days can go back to where it came from. Break: the day
    // it's on faded, so the picker opens on a day you can't pick, or no way back after a move.
    @Test func itsOwnDayIsFree() async throws {
        let (store, _) = await StopRepeatingTests.store(StopRepeatingTests.today([]), then: [])
        store.repeats = ["g1": .init(time: nil, pick: Self.everyTuesday, startsOn: "2026-12-22")]
        func bins(_ day: String, repeats: String? = "g1") -> ReminderItem {
            .init(id: "r1", friendId: nil, what: "Bins", details: "", day: day, pings: [], regularId: repeats)
        }
        let onTuesday = try #require(store.daysTaken(for: bins("2026-12-22")))
        #expect(["2026-12-22", "2026-12-23", "2026-12-29"].map(onTuesday) == [false, false, true])
        let moved = try #require(store.daysTaken(for: bins("2026-12-23")))
        #expect(["2026-12-22", "2026-12-23", "2026-12-29"].map(moved) == [false, false, false])
        #expect(store.daysTaken(for: bins("2026-12-22", repeats: nil)) == nil)
    }
}

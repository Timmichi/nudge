import Testing

@testable import Nudge

/// A rhythm nudge's PROMISE FOR days (specs/011-one-tap-promise): today to the due day, or once overdue to today plus
/// 7 as the server allows; tiles for today, tomorrow and the last day, More… when days sit between.
struct PromiseDaysTests {
    // Due Fri from Tue: Today, Tomorrow, Fri (marked), and More… for Thu. Break: a day past the due day offered, which
    // the server refuses (400 past_due_day), or no way to reach Thu.
    @Test func dueFridayOffersTodayTomorrowAndFriday() {
        let days = PromiseDays(today: "2026-12-15", due: "2026-12-18")
        #expect(days.tiles == ["2026-12-15", "2026-12-16", "2026-12-18"])
        #expect(days.due == "2026-12-18")
        #expect(days.more)
    }

    // Due today: only Today. Due tomorrow: Today and Tomorrow, no More…. Break: tiles after the due day.
    @Test func dueTodayOrTomorrowOffersOnlyThose() {
        #expect(PromiseDays(today: "2026-12-15", due: "2026-12-15").tiles == ["2026-12-15"])
        #expect(!PromiseDays(today: "2026-12-15", due: "2026-12-15").more)
        #expect(PromiseDays(today: "2026-12-15", due: "2026-12-16").tiles == ["2026-12-15", "2026-12-16"])
        #expect(!PromiseDays(today: "2026-12-15", due: "2026-12-16").more)
    }

    // Overdue: up to today plus 7, with no due day marked. Break: an overdue nudge offering no days at all.
    @Test func overdueOffersTheWeekAhead() {
        let days = PromiseDays(today: "2026-12-15", due: "2026-12-10")
        #expect(days.tiles == ["2026-12-15", "2026-12-16", "2026-12-22"])
        #expect(days.last == "2026-12-22")
        #expect(days.due == nil)
        #expect(days.more)
    }
}

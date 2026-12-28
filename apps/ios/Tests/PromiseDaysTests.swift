import Testing

@testable import Nudge

/// "Or promise a day" on a due friend's sheet (specs/008-stars-streak, "Bubbles"; board b1).
@MainActor struct PromiseDaysTests {
    // Board b1, Leo due Wed Dec 30: Thu Dec 31, Fri Jan 1, Sat Jan 2, Sun Jan 3. A promise can be for any day, also past
    // the due day. Break: today offered as a day to promise, days stopping at the due day, or the year's end missed.
    @Test func theNextFourDays() {
        #expect(
            PromiseDayRow.days(after: "2026-12-30") == ["2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
    }
}

import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// What "I did it earlier" says about the picked day before you save it (specs/008-stars-streak, "The flame" and
/// "Logging an earlier day"; board b2). Leo is due every 2 weeks, last on Wed, Dec 30, and the flame is at 22.
struct EarlierDayTests {
    private func note(
        _ day: String, today: String, late: Int, rhythm: Int? = 14, state: FlameState = .paused, others: Int = 0
    ) -> String {
        let all =
            [Flame.Late(friendId: "leo", daysLate: late)] + (0..<others).map { .init(friendId: "\($0)", daysLate: 1) }
        return EarlierDay.note(
            day, today: today, late: late, rhythmDays: rhythm, flame: Flame(state: state, late: all),
            flameDays: state == .out ? 0 : 22
        ).words
    }

    // Board b2, on Thu, Dec 31. Break: a day off, so Wednesday, the due day itself, is called late or gives 22 or 24.
    @Test func wednesdayWasOnTimeAndBringsTheFlameTo23() {
        #expect(note("2026-12-30", today: "2026-12-31", late: 1) == "That’s on time. Your flame goes to 23.")
        #expect(note("2026-12-25", today: "2026-12-31", late: 1) == "That’s on time. Your flame goes to 23.")
    }

    // "The miss goes if the day picked was on time. A day late, and the miss stays." Break: Thursday called on time.
    @Test func aLateDayStillCountsAsAMiss() {
        #expect(
            note("2026-12-31", today: "2027-01-02", late: 3, state: .out)
                == "That’s 1 day late, so it still counts as a miss.")
        #expect(
            note("2027-01-01", today: "2027-01-02", late: 3, state: .out)
                == "That’s 2 days late, so it still counts as a miss.")
    }

    // The phone can't know the number when the flame is out, when Mia is late too, when Leo has been late for two days,
    // or when he'd be due again already. Break: a number promised that the server then doesn't give.
    @Test func noNumberIsPromisedThatOnlyTheServerKnows() {
        let counts = "That’s on time. Save it and Nudge counts your flame again."
        #expect(note("2026-12-30", today: "2027-01-02", late: 3, state: .out) == counts)
        #expect(note("2026-12-30", today: "2026-12-31", late: 1, others: 1) == counts)
        #expect(note("2026-12-30", today: "2027-01-01", late: 2) == counts)
        #expect(note("2026-12-26", today: "2026-12-31", late: 1, rhythm: 5) == counts)
        #expect(note("2026-12-30", today: "2026-12-31", late: 1, rhythm: nil) == counts)
    }

    // Nudge's day starts at 3 AM (rules/day.ts), and the server saves today by it. Break: at 1 AM on Dec 27 the picked
    // tile says Dec 27 and the catch-up lands on Dec 26.
    @Test func afterMidnightTodayIsStillTheDayBefore() throws {
        let one = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 1)))
        #expect(CaughtUpSheet.today(from: one) == "2026-12-26")
        #expect(CaughtUpSheet.today(from: one.addingTimeInterval(3 * 3600)) == "2026-12-27")
    }
}

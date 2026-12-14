import Foundation
import Testing

@testable import Nudge

/// The one line under Today's bubbles (spec F3): the hint while it's due, otherwise "N more ›" or "↺ Back to start",
/// never two things at once.
struct BottomLineTests {
    /// Breaks if the hint and the pill could show together, or the hint didn't come first.
    @Test func aDueHintComesFirst() {
        #expect(BottomLine.showing(hintDue: true, more: true, scrolled: false, held: false) == .hint)
        #expect(BottomLine.showing(hintDue: true, more: false, scrolled: false, held: false) == .hint)
    }

    /// Breaks if "2 more ›" didn't take the line once the hint is over, or showed with nothing more to see.
    @Test func afterTheHintThePillSaysMoreWhenThereIsMore() {
        #expect(BottomLine.showing(hintDue: false, more: true, scrolled: false, held: false) == .more)
        #expect(BottomLine.showing(hintDue: false, more: false, scrolled: false, held: false) == .nothing)
    }

    /// Breaks if a hint that starts with the strip left scrolled is hidden behind "Back to start" (CodeRabbit on #276):
    /// its once-a-day turn would be spent unseen. A swipe ends the hint (Today clears it), and then the pill says
    /// "Back to start".
    @Test func aHintShowsEvenWhenScrolledAndASwipeEndsIt() {
        #expect(BottomLine.showing(hintDue: true, more: true, scrolled: true, held: false) == .hint)
        #expect(BottomLine.showing(hintDue: false, more: true, scrolled: true, held: false) == .backToStart)
    }

    /// Breaks if anything stayed on the line while a bubble is held.
    @Test func holdingABubbleHidesTheLine() {
        for due in [true, false] {
            for more in [true, false] {
                for scrolled in [true, false] {
                    #expect(BottomLine.showing(hintDue: due, more: more, scrolled: scrolled, held: true) == .nothing)
                }
            }
        }
    }

    /// Breaks if the hint showed twice in one day, or never came back the next day.
    @Test func theHintIsDueAtMostOnceADay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 8)))
        let evening = morning.addingTimeInterval(12 * 3600)
        let nextMorning = morning.addingTimeInterval(24 * 3600)
        #expect(BottomLine.hintDue(lastShown: .distantPast, now: morning, calendar: calendar))
        #expect(!BottomLine.hintDue(lastShown: morning, now: evening, calendar: calendar))
        #expect(BottomLine.hintDue(lastShown: evening, now: nextMorning, calendar: calendar))
    }

    /// Breaks if the hint's day turns over at midnight instead of 3 AM (CodeRabbit on #276; spec: Nudge's day ends at
    /// 3 AM): shown at 11:55 PM it would show again at 12:05 AM, the same Nudge day, and then not after 3 AM.
    @Test func theHintsDayTurnsOverAt3AM() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let late = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 23, minute: 55)))
        let pastMidnight = late.addingTimeInterval(10 * 60)
        let before3 = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 2, minute: 59)))
        let after3 = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 3, minute: 1)))
        #expect(!BottomLine.hintDue(lastShown: late, now: pastMidnight, calendar: calendar))
        #expect(!BottomLine.hintDue(lastShown: late, now: before3, calendar: calendar))
        #expect(BottomLine.hintDue(lastShown: late, now: after3, calendar: calendar))
        #expect(BottomLine.hintDue(lastShown: before3, now: after3, calendar: calendar))
    }

    /// Breaks if the 3 AM turnover is found by taking 3 hours off the clock (CodeRabbit on #276): on the days the clocks
    /// change, the turnover lands on the wrong day. Nov 1 2026 (clocks go back at 2 AM): shown at 12:30 AM, the hint isn't
    /// due again at 2:30 AM. Mar 8 2026 (clocks go forward at 2 AM): shown the evening before, it's due at 3:30 AM.
    @Test func theHintsDayTurnsOverAt3AMWhenTheClocksChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
            try #require(
                calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
        }
        let back = try at(11, 1, 0, 30)
        let backLater = back.addingTimeInterval(3 * 3600)  // 2:30 AM, after the clocks went back
        #expect(!BottomLine.hintDue(lastShown: back, now: backLater, calendar: calendar))
        #expect(BottomLine.hintDue(lastShown: back, now: try at(11, 1, 3, 1), calendar: calendar))
        #expect(BottomLine.hintDue(lastShown: try at(3, 7, 22, 0), now: try at(3, 8, 3, 30), calendar: calendar))
    }

    /// Breaks if the hold hint could come back after a change of day, or the days hint came before the first drag
    /// (CodeRabbit on #279): after a change of day there are no hints, ever.
    @Test func afterAChangeOfDayNoHintEver() {
        for held in [true, false] {
            #expect(BottomLine.hint(heldOnce: held, pagedOnce: true, bubbles: true, otherDays: true) == nil)
        }
        #expect(BottomLine.hint(heldOnce: false, pagedOnce: false, bubbles: true, otherDays: true) == .hold)
        #expect(BottomLine.hint(heldOnce: true, pagedOnce: false, bubbles: true, otherDays: true) == .days)
        #expect(BottomLine.hint(heldOnce: true, pagedOnce: false, bubbles: true, otherDays: false) == nil)
    }

    /// Breaks if the hold hint shows with no bubble to hold (the last one answered from its sheet), or an empty today
    /// keeps the days hint away while tomorrow has a promise (CodeRabbit on #276 and #279).
    @Test func theHoldHintNeedsABubbleAndTheDaysHintDoesnt() {
        #expect(BottomLine.hint(heldOnce: false, pagedOnce: false, bubbles: false, otherDays: true) == nil)
        #expect(BottomLine.hint(heldOnce: true, pagedOnce: false, bubbles: false, otherDays: true) == .days)
    }
}

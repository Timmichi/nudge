import CoreGraphics
import Testing

@testable import Nudge

/// Swiping between days on Today (spec F3, Q25): the swipe must go 180 pt, the board follows at about a third of the
/// finger, only past the line does the day change, and the board goes forward from today only.
struct DayPagingTests {
    /// Breaks if the line moves or goes: a 150 pt swipe would change day by accident; 180 pt and more does change it.
    @Test func onlyPastTheLineDoesTheDayChange() {
        let paging = DayPaging(day: 0, days: 7)
        #expect(paging.landing(-150) == 0)
        #expect(paging.landing(-180) == 1)
        #expect(DayPaging(day: 3, days: 7).landing(200) == 2)
    }

    /// Breaks if the board stops being heavy: it follows a third of the way (63 pt of a 180 pt swipe), and past today
    /// or the last day it barely moves and never arms, so there's no swiping back before today.
    @Test func theBoardFollowsHeavilyAndStopsAtTheEnds() {
        let today = DayPaging(day: 0, days: 7)
        #expect(abs(today.shift(-180) + 63) < 0.01)
        #expect(abs(today.shift(200) - 30) < 0.01)
        #expect(!today.armed(400))
        #expect(today.landing(400) == 0)
        let last = DayPaging(day: 6, days: 7)
        #expect(last.landing(-400) == 6)
        #expect(last.cue(-50) == nil)
        #expect(last.cue(50) == 5)
    }

    /// Breaks if the bubbles' scroll and the day swipe get mixed up (spec Q25: the swipe scrolls five or more first, and
    /// only at their end goes on to the next day). With four or fewer any clear sideways swipe pages; a mostly up-down
    /// drag or a short wobble never does.
    @Test func bubblesThatScrollGoFirst() {
        let left = CGSize(width: -60, height: 10)
        #expect(DayPaging.pages(left, hasStrip: false, atStart: true, atEnd: true))
        #expect(!DayPaging.pages(left, hasStrip: true, atStart: true, atEnd: false))
        #expect(DayPaging.pages(left, hasStrip: true, atStart: false, atEnd: true))
        #expect(!DayPaging.pages(CGSize(width: 60, height: 10), hasStrip: true, atStart: false, atEnd: true))
        #expect(!DayPaging.pages(CGSize(width: -40, height: 30), hasStrip: false, atStart: true, atEnd: true))
        #expect(!DayPaging.pages(CGSize(width: -15, height: 0), hasStrip: false, atStart: true, atEnd: true))
    }

    /// Breaks if a diagonal drag that scrolls the bubbles to their end goes on to change day (CodeRabbit on #279): only a
    /// clearly sideways one, pushed past the strip's end, does.
    @Test func onlyAClearlySidewaysScrollGoesOnToTheNextDay() {
        #expect(!DayPaging.handsOver(CGSize(width: -90, height: -85), pastStripEnd: true))
        #expect(DayPaging.handsOver(CGSize(width: -90, height: -10), pastStripEnd: true))
        #expect(!DayPaging.handsOver(CGSize(width: -90, height: -10), pastStripEnd: false))
    }

    /// Breaks if a swipe that began changing day and then turned back skips bubbles still to see (CodeRabbit on #279):
    /// right at the strip's start, then back left, it scrolls the bubbles first. Turned back at the end, it scrolls them
    /// back; with no strip, or still going the paging way, it keeps changing day.
    @Test func aSwipeThatTurnsBackScrollsTheBubblesFirst() {
        #expect(DayPaging.turnsBack(-30, hasStrip: true, atStart: true, atEnd: false))
        #expect(!DayPaging.turnsBack(30, hasStrip: true, atStart: true, atEnd: false))
        #expect(DayPaging.turnsBack(20, hasStrip: true, atStart: false, atEnd: true))
        #expect(!DayPaging.turnsBack(-30, hasStrip: false, atStart: true, atEnd: true))
        #expect(!DayPaging.turnsBack(0, hasStrip: true, atStart: true, atEnd: false))
    }

    /// Breaks if another day's line goes back to adding words after its date, which cut it off next to the streak and
    /// stars ("TUE, DEC 15 · PLAN…", Tim 2026-12-14): it says the date alone, as on Today.
    @Test func anotherDaysLineIsItsDateAlone() {
        #expect(
            TodayView.dateLine(for: 2, today: "Mon, Dec 14", nextDays: ["2026-12-15", "2026-12-16"]) == "Wed, Dec 16")
        #expect(TodayView.dateLine(for: 0, today: "Mon, Dec 14", nextDays: ["2026-12-15"]) == "Mon, Dec 14")
    }

    /// Tim, 2026-12-15: while the stars chip shows "770 / 800", the date beside it is the weekday and day alone ("TUE
    /// 24" in the header's capitals), never cut off with "…". Breaks if the line keeps its month next to the wider chip.
    @Test func theDateIsShortWhileTheChipShowsTheWeek() {
        let next = ["2026-11-25", "2026-11-26"]
        #expect(TodayView.dateLine(for: 0, today: "Tue, Nov 24", nextDays: next, short: "2026-11-24") == "Tue 24")
        #expect(TodayView.dateLine(for: 2, today: "Tue, Nov 24", nextDays: next, short: "2026-11-24") == "Thu 26")
    }
}

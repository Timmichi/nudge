import Foundation
import Testing

@testable import Nudge

/// What a move costs, said on the Day page before it moves (specs/013-edit-in-place, "Moving the day", 2026-12-16).
/// The expected words are the spec's: Basketball with Sam, first set for Fri Nov 27, today Tue Nov 24, a meet-up's
/// bonus of 40 stars.
@MainActor struct MoveCostTests {
    private static let today = "2026-11-24"

    private func promise(day: String = "2026-11-27", bonusOnOffer: Bool = true, stars: Int? = 40) -> MoveCost.Promise {
        MoveCost.Promise(day: day, bonusOnOffer: bonusOnOffer, bonusStars: stars)
    }

    // Break: a day that ends the bonus saving at once with nothing said, or the line losing the server's stars.
    @Test func anotherDayWithTheBonusOnOfferSaysItEnds() {
        #expect(
            MoveCost.of(promise(), picked: "2026-11-29", today: Self.today)
                == MoveCost(
                    kind: .endsBonus, line: "Moving it to Sun ends the Kept your word bonus (+40 ★).",
                    button: "Move to Sun"))
    }

    // Tim, 2026-12-16: the bonus is only for its day, so doing it early says it ends, before, and only while it's on
    // offer. Break: the line on its day, with no bonus to lose, or without the server's stars.
    @Test func doingItEarlySaysTheBonusEnds() {
        #expect(
            MoveCost.earlyKeep(promise(), today: Self.today) == "Doing it today ends the Kept your word bonus (+40 ★).")
        #expect(
            MoveCost.earlyKeep(promise(stars: nil), today: Self.today)
                == "Doing it today ends the Kept your word bonus.")
        #expect(MoveCost.earlyKeep(promise(day: Self.today), today: Self.today) == nil)
        #expect(MoveCost.earlyKeep(promise(bonusOnOffer: false), today: Self.today) == nil)
    }

    // Break: a number made up for a promise with several friends, where the server's is per friend.
    @Test func withNoNumberTheLineLeavesItOut() {
        #expect(
            MoveCost.of(promise(stars: nil), picked: "2026-11-29", today: Self.today)?.line
                == "Moving it to Sun ends the Kept your word bonus.")
    }

    // Break: today treated as any other day, so the promise locks with no warning.
    @Test func todaySaysItLocks() {
        #expect(
            MoveCost.of(promise(day: "2026-11-28", bonusOnOffer: false), picked: Self.today, today: Self.today)
                == MoveCost(
                    kind: .locks,
                    line: "On its day a promise is locked. You can't move it again: you keep it or say you can't "
                        + "make it.",
                    button: "Move to today"))
    }

    // Break: the lock said without the bonus it also ends, or as two lines.
    @Test func todayWithTheBonusOnOfferSaysBothInOneLine() {
        #expect(
            MoveCost.of(promise(), picked: Self.today, today: Self.today)?.line
                == "Moving it to today ends the Kept your word bonus (+40 ★) and locks its day: you can't move it again."
        )
    }

    // Tim, 2026-12-16: moving back to its first day brings the bonus back. Break: the bonus counted as gone for good
    // after one move (so moving back warns, and moving away again says nothing), or offered off its first day, or
    // offered on its first day by a reading that never offered it (a make-up, or one promised on its day).
    @Test func theBonusIsOnOfferAgainBackOnItsFirstDay() throws {
        let reading = { (day: String, offered: Bool) in
            try #require(
                PromiseItem(
                    id: "basketball", isPromise: true, text: "Basketball", details: "", countsAs: "meet_up", day: day,
                    time: nil, place: nil, keptYourWord: offered, state: "open", friends: [], firstDay: "2026-11-27",
                    bonusStars: 40))
        }
        let offered = try reading("2026-11-27", true)
        let moved = try reading("2026-11-28", false)
        #expect(!MoveCost.bonusOnOffer(saved: "2026-11-28", readings: [moved, offered]))
        #expect(MoveCost.bonusOnOffer(saved: "2026-11-27", readings: [moved, offered]))
        #expect(!MoveCost.bonusOnOffer(saved: "2026-11-27", readings: [try reading("2026-11-27", false)]))
        // Back on Fri and the bonus on offer again, so Sun warns again; Fri itself is free.
        #expect(MoveCost.of(promise(), picked: "2026-11-29", today: Self.today)?.kind == .endsBonus)
        #expect(
            MoveCost.of(promise(day: "2026-11-28", bonusOnOffer: false), picked: "2026-11-27", today: Self.today) == nil
        )
    }

    // Break: a cost asked for where nothing is lost: the bonus already gone and not today, or the day it's already on.
    @Test func nothingToLoseHasNoCost() {
        #expect(
            MoveCost.of(promise(day: "2026-11-28", bonusOnOffer: false), picked: "2026-11-30", today: Self.today) == nil
        )
        #expect(MoveCost.of(promise(), picked: "2026-11-27", today: Self.today) == nil)
    }

    // Break: a date past the week said as a bare weekday, which could be any of several.
    @Test func daysAfterTheWeekSayTheDate() {
        #expect(MoveCost.words("2026-11-25", today: Self.today) == "tomorrow")
        #expect(MoveCost.words("2026-11-30", today: Self.today) == "Mon")
        #expect(MoveCost.words("2026-12-01", today: Self.today) == "Tue Dec 1")
    }
}

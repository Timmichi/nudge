import Foundation
import Testing

@testable import Nudge

/// What a move costs, said on the Day page before it moves (specs/013-edit-in-place, "Moving the day", 2026-12-16).
/// The expected words are the spec's: Basketball with Sam, first set for Fri Nov 27, today Tue Nov 24, a meet-up's
/// bonus of 40 stars.
@MainActor struct MoveCostTests {
    private static let today = "2026-11-24"

    private func promise(
        day: String = "2026-11-27", bonusOnOffer: Bool = true, stars: Int? = 40, makesUp: Bool = false,
        undo: Bool = false
    ) -> MoveCost.Promise {
        MoveCost.Promise(
            day: day, firstDay: "2026-11-27", bonusOnOffer: bonusOnOffer, bonusStars: stars, makesUp: makesUp,
            undoBringsBonusBack: undo)
    }

    // Break: a day that ends the bonus saving at once with nothing said, or the line losing the server's stars.
    @Test func anotherDayWithTheBonusOnOfferSaysItEnds() {
        #expect(
            MoveCost.of(promise(), picked: "2026-11-29", today: Self.today)
                == MoveCost(
                    kind: .endsBonus, line: "Moving it to Sun ends the Kept your word bonus (+40 ★).",
                    button: "Move to Sun"))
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

    // Break: moving back to the first day saving at once as if it brought the bonus back.
    @Test func backToItsFirstDaySaysTheBonusStaysGone() {
        #expect(
            MoveCost.of(promise(day: "2026-11-28", bonusOnOffer: false), picked: "2026-11-27", today: Self.today)
                == MoveCost(
                    kind: .noBonusBack, line: "Moving it back to Fri won't bring back the Kept your word bonus.",
                    button: "Move back to Fri"))
    }

    // Break: Undo, the one way to get the bonus back while it shows, not pointed to.
    @Test func backWhileUndoCanStillTakeTheMoveBackPointsToUndo() {
        #expect(
            MoveCost.of(
                promise(day: "2026-11-28", bonusOnOffer: false, undo: true), picked: "2026-11-27", today: Self.today)?
                .line
                == "Moving it back to Fri won't bring back the Kept your word bonus. Tap Undo at the top to get it back."
        )
    }

    // Break: a cost asked for where nothing is lost: the bonus already gone and not today, Pick a new day's promise
    // going back to its own first day, or the day it's already on.
    @Test func nothingToLoseHasNoCost() {
        let moved = promise(day: "2026-11-28", bonusOnOffer: false)
        #expect(MoveCost.of(moved, picked: "2026-11-30", today: Self.today) == nil)
        #expect(
            MoveCost.of(
                promise(day: "2026-11-28", bonusOnOffer: false, makesUp: true),
                picked: "2026-11-27", today: Self.today) == nil)
        #expect(MoveCost.of(promise(), picked: "2026-11-27", today: Self.today) == nil)
    }

    // Break: a date past the week said as a bare weekday, which could be any of several.
    @Test func daysAfterTheWeekSayTheDate() {
        #expect(MoveCost.words("2026-11-25", today: Self.today) == "tomorrow")
        #expect(MoveCost.words("2026-11-30", today: Self.today) == "Mon")
        #expect(MoveCost.words("2026-12-01", today: Self.today) == "Tue Dec 1")
    }
}

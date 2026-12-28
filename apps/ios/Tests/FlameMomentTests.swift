import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The flame going up on Today (specs/008-stars-streak, "Screens": "the number rolls up when it grows"), and the full
/// screen on the days it changes colour.
@MainActor struct FlameMomentTests {
    private let clock = ManualClock()
    private static let up = Flame.WentUp(from: 22, to: 23, milestone: nil)

    @MainActor final class Seen { var times = 0 }

    private func board(_ wentUp: Flame.WentUp?, days: Int = 23) -> TodayBoard {
        TodayBoard(hasFriends: true, days: [], streak: days, flame: Flame(state: .going, wentUp: wentUp))
    }

    // The board that says it went up already has the new number: the header waits on 22, then rolls to 23 with a glow,
    // and only then is the server told. Break: 23 there before the roll, no glow, or seen sent before it showed.
    @Test func theHeaderHoldsTheOldNumberUntilItRolls() async {
        let moment = FlameMoment(clock: clock)
        let seen = Seen()
        #expect(moment.days(board(Self.up)) == 22)
        #expect(moment.days(board(nil)) == 23)
        let playing = Task { await moment.play(Self.up, reduceMotion: false) { seen.times += 1 } }
        await clock.waitForSleepers()
        #expect(moment.days(board(Self.up)) == 22 && seen.times == 0)
        clock.advance(by: FlameMoment.beat)
        await clock.waitForSleepers()
        #expect(moment.days(board(Self.up)) == 23 && moment.glow && seen.times == 1)
        clock.advance(by: FlameMoment.glowFor)
        await playing.value
        #expect(!moment.glow)
    }

    // Leaving Today before it rolls keeps it for later, and it plays once. Break: a sheet opening first using it up, or
    // Today read again before the server heard playing it twice.
    @Test func cutShortItPlaysLaterAndOnlyOnce() async {
        let moment = FlameMoment(clock: clock)
        let seen = Seen()
        let first = Task { await moment.play(Self.up, reduceMotion: false) { seen.times += 1 } }
        await clock.waitForSleepers()
        first.cancel()
        await first.value
        #expect(moment.days(board(Self.up)) == 22 && seen.times == 0)
        for _ in 0..<2 { await moment.play(Self.up, reduceMotion: true) { seen.times += 1 } }
        #expect(moment.days(board(Self.up)) == 23 && seen.times == 1)
        // Reduce Motion: the new number at once, with no glow.
        #expect(!moment.glow)
    }

    // A flame that went from 28 to 31 by logging an earlier day passed 30: the full screen is the 30 day one, and a tap
    // leaves Today with 31. Break: no screen because 31 isn't a colour day, or it coming back after the tap.
    @Test func passingAColourDayShowsItsScreenOnce() async {
        let moment = FlameMoment(clock: clock)
        let seen = Seen()
        let up = Flame.WentUp(from: 28, to: 31, milestone: 30)
        await moment.play(up, reduceMotion: false) { seen.times += 1 }
        #expect(moment.milestone == 30 && seen.times == 1)
        moment.carryOn()
        await moment.play(up, reduceMotion: false) { seen.times += 1 }
        #expect(moment.milestone == nil && seen.times == 1)
        #expect(moment.days(board(up, days: 31)) == 31)
    }
}

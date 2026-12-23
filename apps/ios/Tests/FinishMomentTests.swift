import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Today's moment after the check-in (specs/008-stars-streak, "Finishing the check-in"; frames `UpNext/check-in
/// cleared · sheet gone`, `· flame`, `· chip drops in`, `· still`, `· Reduce Motion`, `UpNext/missed day`): the
/// flame rolls up, the dark chip drops in with the pip chip, both fade after 4 s, and the server hears it was shown.
@MainActor struct FinishMomentTests {
    private let clock = ManualClock()

    private static let monday = FinishedDay(
        day: "2026-12-14", cleared: true, streak: (41, 42),
        pips: [.init(friendId: "priya", from: 3, to: 4), .init(friendId: "gone", from: 2, to: 1)])

    /// Plays `day` with a stand-in for POST /check-in/finished/seen, returning the moment and the days it was told.
    private func playing(_ day: FinishedDay, reduceMotion: Bool = false) async -> (FinishMoment, Seen) {
        let moment = FinishMoment(clock: clock)
        let seen = Seen()
        Task { await moment.play(day, reduceMotion: reduceMotion) { seen.add($0) } }
        await started(moment)
        return (moment, seen)
    }

    @MainActor final class Seen {
        private(set) var days: [String] = []
        func add(_ day: String) { days.append(day) }
    }

    /// Waits until the moment has begun and reached its first sleep, or its full screen.
    private func started(_ moment: FinishMoment) async {
        for _ in 0..<5000 where moment.playing == nil { try? await Task.sleep(for: .milliseconds(1)) }
        await settle(moment)
    }

    /// Lets the moment's task run up to its next sleep, its full screen or its end, however busy the machine is: a
    /// sleep starts and ends off the main actor, which yielding alone doesn't wait for (up to 5 s).
    private func settle(_ moment: FinishMoment) async {
        for _ in 0..<20 { await Task.yield() }
        for _ in 0..<5000 where moment.playing != nil && moment.milestone == nil && !clock.isSleptOn {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Moves the clock on one sleep at a time, as real time would.
    private func advance(_ moment: FinishMoment, _ duration: Duration) async {
        clock.advance(by: duration)
        await settle(moment)
    }

    /// The beat, then the roll: the chips are in.
    private func toChips(_ moment: FinishMoment) async {
        await advance(moment, FinishMoment.beat)
        await advance(moment, FinishMoment.chipsAfter)
    }

    // "The flame rolls up by one": the header holds the old number until the flame rolls, glows while it does, and
    // the chips come in after it. Break: the header jumping to 42 before the moment, no glow, or the chips first.
    @Test func theFlameRollsUpThenTheChipsDropIn() async {
        let (moment, _) = await playing(Self.monday)
        #expect(moment.streak(header: 42, waiting: Self.monday) == 41)
        #expect(!moment.chipsShown)
        await advance(moment, .milliseconds(300))
        #expect(moment.streak(header: 42, waiting: Self.monday) == 42)
        #expect(moment.glow)
        await advance(moment, .milliseconds(500))
        #expect(moment.chipsShown)
        await advance(moment, .milliseconds(400))
        #expect(!moment.glow)
    }

    // The board that brings the moment already has the new streak: the header waits on the old one until the moment
    // starts, so it never shows 42, then 41, then rolls. Break: the header reading the board's number before playing.
    @Test func theHeaderHoldsTheOldNumberBeforeTheMoment() {
        let moment = FinishMoment(clock: clock)
        #expect(moment.streak(header: 42, waiting: Self.monday) == 41)
        #expect(moment.streak(header: 42, waiting: nil) == 42)
    }

    // "It plays once, on one phone: the app marks it shown", once it has shown, so a moment that never shows can
    // play later. Break: seen sent before the chips show, sent twice, or never.
    @Test func itTellsTheServerOnceTheChipsShow() async {
        let (moment, seen) = await playing(Self.monday)
        #expect(seen.days.isEmpty)
        await toChips(moment)
        #expect(moment.chipsShown)
        #expect(seen.days == ["2026-12-14"])
        await advance(moment, .milliseconds(400))
        await advance(moment, .milliseconds(3600))
        #expect(!moment.chipsShown)
        #expect(seen.days == ["2026-12-14"])
    }

    // "The chips fade after 4 seconds." Break: the chips staying, or going before 4 s.
    @Test func theChipsFadeAfterFourSeconds() async {
        let (moment, _) = await playing(Self.monday)
        await toChips(moment)
        // The glow fades 0.4 s in; the chips stay on.
        await advance(moment, .milliseconds(400))
        await advance(moment, .milliseconds(3500))
        #expect(moment.chipsShown)
        await advance(moment, .milliseconds(100))
        #expect(!moment.chipsShown)
    }

    // "Reduce Motion: the same end state, with no motion": the header already reads 42, no glow, and the chips show
    // at once. Break: the roll or the glow kept with Reduce Motion on.
    @Test func reduceMotionShowsTheEndAtOnce() async {
        let (moment, seen) = await playing(Self.monday, reduceMotion: true)
        #expect(moment.streak(header: 42, waiting: Self.monday) == 42)
        #expect(!moment.glow)
        #expect(moment.chipsShown)
        #expect(seen.days == ["2026-12-14"])
    }

    // A quiet or missed day doesn't move the flame ("from == to: don't roll"). Break: a glow on a day the streak
    // stayed.
    @Test func aDayTheStreakStayedDoesntRoll() async {
        let missed = FinishedDay(day: "2026-12-14", cleared: false, streak: (41, 41), pips: [])
        let (moment, _) = await playing(missed)
        await advance(moment, .milliseconds(300))
        #expect(!moment.glow)
    }

    // A tap or a scroll on Today ends it early. Break: the chips staying their 4 s whatever you do.
    @Test func aTapEndsIt() async {
        let (moment, _) = await playing(Self.monday)
        await toChips(moment)
        moment.end()
        #expect(!moment.chipsShown)
    }

    // A tap or scroll before the chips are in still ends it: they don't drop in after. Break: `end()` leaving the
    // play running.
    @Test func aTapDuringTheBeatStopsIt() async {
        let (moment, seen) = await playing(Self.monday)
        moment.end()
        await toChips(moment)
        #expect(!moment.chipsShown)
        #expect(seen.days.isEmpty)
        #expect(moment.streak(header: 42, waiting: Self.monday) == 42)
    }

    // Leaving Today before the chips show (another tab, a sheet) cuts it short, and it plays from the start when Today
    // shows again. Break: the day counted as played before it showed, so it's lost until the app opens again.
    @Test func leavingBeforeTheChipsPlaysItAgain() async {
        let moment = FinishMoment(clock: clock)
        let seen = Seen()
        let first = Task { await moment.play(Self.monday, reduceMotion: false) { seen.add($0) } }
        await started(moment)
        first.cancel()
        await settle(moment)
        #expect(moment.streak(header: 42, waiting: Self.monday) == 41)
        Task { await moment.play(Self.monday, reduceMotion: false) { seen.add($0) } }
        await started(moment)
        await toChips(moment)
        #expect(moment.chipsShown)
        #expect(seen.days == ["2026-12-14"])
    }

    // "Back to Today on day 30 opens this in place of the chips", and "tap anywhere: Today shows 30 and the 'Monday
    // cleared · 30' chip, with no second animation." Break: the roll and chips playing under the full screen, the
    // chips missing after the tap, or a glow then.
    @Test func dayThirtyShowsTheFullScreenFirst() async {
        let thirty = FinishedDay(day: "2026-12-14", cleared: true, streak: (29, 30), pips: [])
        let (moment, seen) = await playing(thirty)
        #expect(moment.milestone == thirty)
        #expect(seen.days == ["2026-12-14"])
        await toChips(moment)
        #expect(!moment.chipsShown)
        #expect(!moment.glow)
        moment.carryOn()
        await settle(moment)
        #expect(moment.milestone == nil)
        #expect(moment.chipsShown)
        #expect(!moment.glow)
        #expect(moment.streak(header: 30, waiting: thirty) == 30)
        await advance(moment, FinishMoment.stays)
        #expect(!moment.chipsShown)
    }

    // Only the flame's colour days take the full screen. Break: day 42 covering Today.
    @Test func anOrdinaryDayHasNoFullScreen() async {
        let (moment, _) = await playing(Self.monday)
        #expect(moment.milestone == nil)
    }

    // Something else ending the moment (a sheet opening over Today) closes the full screen too, so it can't be left
    // up with nothing able to close it. Break: `end()` leaving `milestone` set.
    @Test func endingItClosesTheFullScreen() async {
        let thirty = FinishedDay(day: "2026-12-14", cleared: true, streak: (29, 30), pips: [])
        let (moment, _) = await playing(thirty)
        moment.end()
        #expect(moment.milestone == nil)
        #expect(!moment.chipsShown)
    }
}

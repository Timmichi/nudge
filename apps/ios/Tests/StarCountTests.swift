import CoreGraphics
import NudgeUI
import Testing

@testable import Nudge

/// The stars chip counts up as the flying stars land (the motion prototype's `land`): it shows the store's total less
/// what is still on its way, and ends on the total.
@MainActor struct StarCountTests {
    /// Breaks if the flying stars' parts don't add up to what was earned (the last one not carrying the rest), so the
    /// count stops short of the total, or overshoots it.
    @Test(arguments: [40, 7, 83, 10, 3])
    func theFlyingStarsAddUpToWhatWasEarned(earned: Int) {
        let pieces = StarFlight.pieces(for: earned)
        let shares = (0..<pieces).map { StarFlight.share(of: earned, piece: $0, of: pieces) }
        #expect(shares.reduce(0, +) == earned)
        #expect(shares.allSatisfy { $0 >= 0 })
    }

    /// Done with 40 stars: the header leaves the 40 out from the moment the store adds them, and has them all once every
    /// star has landed. Breaks if the count jumps ahead before the stars fly, counts them twice, or never catches up.
    @Test func theCountCatchesUpAsEachStarLands() {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        effects.owe(moment, reduceMotion: false)
        #expect(effects.owed == 40)
        effects.play(moment, at: CGPoint(x: 100, y: 300), reduceMotion: false)
        #expect(effects.owed == 40)
        let flying = effects.stars
        #expect(!flying.isEmpty)
        for star in flying.dropLast() { effects.landed(star) }
        #expect(effects.owed > 0 && effects.owed < 40)
        if let last = flying.last { effects.landed(last) }
        #expect(effects.owed == 0)
    }

    /// Breaks if Reduce Motion (no stars fly) holds the count back, so the header never shows what was earned.
    @Test func withReduceMotionTheCountMovesAtOnce() {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        effects.owe(moment, reduceMotion: true)
        effects.play(moment, at: .zero, reduceMotion: true)
        #expect(effects.owed == 0)
    }

    /// Kept your word's beat called off (another pill took the done pill's place): its bonus counts at once instead of
    /// waiting for stars that will never fly. Breaks if the header stays short by the bonus.
    @Test func aBeatCalledOffStillCountsItsBonus() async {
        let effects = DoneEffects()
        let bonus = TodayStore.Moment(bubbleId: "p1", kind: .keptYourWord(20), counted: true)
        effects.owe(bonus, reduceMotion: false)
        effects.play(bonus, at: .zero, reduceMotion: false)
        #expect(effects.owed == 20)
        effects.stop()
        #expect(effects.owed == 0)
    }

    /// Did it on a sheet: the stars burst once the sheet has slid away, and the header leaves them out until then. Breaks
    /// if they burst behind it, are lost, or count early.
    @Test func behindASheetTheStarsWaitUntilItsGone() async {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        effects.sheet(open: true)
        effects.owe(moment, reduceMotion: false)
        effects.sheet(open: false)
        effects.play(moment, at: CGPoint(x: 100, y: 300), reduceMotion: false)
        #expect(effects.bursts.isEmpty && effects.stars.isEmpty && effects.owed == 40)
        for _ in 0..<200 where effects.bursts.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(effects.bursts.count == 1 && !effects.stars.isEmpty && effects.owed == 40)
    }

    /// Leo, first of three, done from a sheet: his bubble stays first until the sheet has slid away, then leaves as his
    /// stars burst. One skipped from a sheet goes at once. Breaks if the next bubble has moved into Leo's place by the
    /// time the stars come, so they burst out of that one (seen on film).
    @Test func aBubbleDoneFromASheetLeavesWithItsStars() async {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "Leo", kind: .done(stars: 40), counted: true)
        #expect(effects.drawing(all, on: today, moment: nil).map(\.id) == ["Leo", "Mom", "Sam"])
        effects.sheet(open: true)
        #expect(effects.drawing([all[0], all[1]], on: today, moment: nil).map(\.id) == ["Leo", "Mom"])
        effects.sheet(open: false)
        #expect(effects.drawing([all[1]], on: today, moment: moment).map(\.id) == ["Leo", "Mom"])
        effects.play(moment, at: .zero, reduceMotion: false)
        #expect(effects.drawing([all[1]], on: today, moment: moment).map(\.id) == ["Leo", "Mom"])
        for _ in 0..<200 where effects.bursts.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(effects.bursts.count == 1 && effects.drawing([all[1]], on: today, moment: moment).map(\.id) == ["Mom"])
    }

    /// Leo done at the week's limit on stars: the bubble showed 40 and the server paid none, so the total falls back. Leo
    /// stays lit, with Reduce Motion too, until a refused save puts his bubble back. Breaks if the light goes with the
    /// stars, or stays for a save that didn't happen.
    @Test(arguments: [false, true]) func theFriendStaysLitWhenNoStarsArePaid(reduceMotion: Bool) {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "Leo", kind: .done(stars: 40), counted: true)
        effects.owe(moment, reduceMotion: reduceMotion)
        effects.play(moment, with: [.init(name: "Leo")], at: .zero, reduceMotion: reduceMotion)
        effects.fell(by: 40)
        #expect(effects.stars.isEmpty && effects.owed == 0)
        #expect(effects.lit.flatMap(\.people).map(\.name) == ["Leo"])
        effects.cameBack(["Leo"])
        #expect(effects.lit.isEmpty)
    }

    private let today = "2026-12-28"
    private let all = ["Leo", "Mom", "Sam"].map {
        Bubble(id: $0, kind: .promise, eyebrow: "Promise", title: "Call", stars: 40, people: [.init(name: $0)])
    }

    /// Leo done and undone, then called off from his sheet: he goes at once, though the store still has the old done.
    /// Breaks if a called-off bubble stays on the board behind "Still want to…?".
    @Test func anOldDoneDoesntKeepABubble() {
        let effects = DoneEffects()
        let old = TodayStore.Moment(bubbleId: "Leo", kind: .done(stars: 40), counted: true)
        _ = effects.drawing([all[1]], on: today, moment: old)
        effects.play(old, at: .zero, reduceMotion: false)
        _ = effects.drawing(all, on: today, moment: old)
        effects.sheet(open: true)
        #expect(effects.drawing([all[1], all[2]], on: today, moment: old).map(\.id) == ["Mom", "Sam"])
    }

    /// Leo done from his sheet, and tomorrow's pill tapped as it slides away: he isn't drawn on tomorrow. Breaks if a
    /// finished bubble shows for a moment on another day's board.
    @Test func aFinishedBubbleNeverShowsOnAnotherDay() {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "Leo", kind: .done(stars: 40), counted: true)
        effects.sheet(open: true)
        _ = effects.drawing(all, on: today, moment: nil)
        effects.play(moment, at: .zero, reduceMotion: false)
        #expect(effects.drawing([all[1]], on: today, moment: moment).map(\.id) == ["Leo", "Mom"])
        #expect(effects.drawing([all[2]], on: "2026-12-29", moment: moment).map(\.id) == ["Sam"])
    }

    /// The board moves Leo's bubble while the sheet is still open: his stars burst where he is as they play. Breaks if
    /// they burst where he was when he was marked done.
    @Test func theStarsBurstWhereTheBubbleIsByThen() async {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "Leo", kind: .done(stars: 40), counted: true)
        var leo = CGPoint(x: 100, y: 200)
        effects.sheet(open: true)
        effects.play(moment, at: leo, reduceMotion: false)
        leo = CGPoint(x: 200, y: 300)
        effects.sheet(open: false)
        for _ in 0..<200 where effects.bursts.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(effects.bursts.map(\.origin) == [leo])
    }

    /// "Anything to remember?" takes the first sheet's place and stays open: the stars wait for it too, past the time
    /// stars that never fly are counted after. Breaks if the count climbs early, or the stars play behind it.
    @Test func aSecondSheetKeepsTheStarsWaiting() async {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        effects.sheet(open: true)
        effects.owe(moment, reduceMotion: false)
        effects.play(moment, at: .zero, reduceMotion: false)
        try? await Task.sleep(for: NudgeMotion.bonusDelay + .milliseconds(1200))
        #expect(effects.bursts.isEmpty && effects.owed == 40)
    }

    /// "Anything to remember?" open past the done pill's time, or the server paying 30 of the 40 shown: once the sheet is
    /// gone both beats still play, and the header ends on the total. Breaks if the pill timing out drops the gold burst,
    /// or a smaller payment drops the whole moment.
    @Test func behindASheetNothingIsLost() async {
        let effects = DoneEffects()
        let done = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        let bonus = TodayStore.Moment(bubbleId: "p1", kind: .keptYourWord(20), counted: true)
        effects.sheet(open: true)
        for moment in [done, bonus] {
            effects.owe(moment, reduceMotion: false)
            effects.play(moment, at: .zero, reduceMotion: false)
        }
        effects.fell(by: 10)
        effects.stop()
        #expect(effects.owed == 50)
        effects.sheet(open: false)
        var big: [Bool] = []
        for _ in 0..<400 where big.count < 2 {
            try? await Task.sleep(for: .milliseconds(10))
            for star in effects.stars { effects.landed(star) }
            if let burst = effects.bursts.last, big.last != burst.big { big.append(burst.big) }
        }
        #expect(big == [false, true])
        #expect(effects.owed == 0)
    }

    /// The save was refused while a sheet was open, so the bubble is back: nothing plays for it. Breaks if stars burst
    /// for something that didn't happen.
    @Test func aRefusedSaveBehindASheetPlaysNothing() async {
        let effects = DoneEffects()
        let moment = TodayStore.Moment(bubbleId: "p1", kind: .done(stars: 40), counted: true)
        effects.sheet(open: true)
        effects.owe(moment, reduceMotion: false)
        effects.play(moment, at: .zero, reduceMotion: false)
        effects.fell(by: 40)
        effects.cameBack(["p1"])
        effects.sheet(open: false)
        for _ in 0..<200 where effects.behindSheet { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(!effects.behindSheet && effects.bursts.isEmpty && effects.owed == 0)
    }

    /// A sheet that stayed open past the time the gold pill slides in: the gold burst plays as the sheet goes. Breaks if
    /// it starts its wait over, well after its pill.
    @Test func aLateGoldBurstDoesntWaitAgain() async {
        let effects = DoneEffects()
        let bonus = TodayStore.Moment(bubbleId: "p1", kind: .keptYourWord(20), counted: true)
        effects.sheet(open: true)
        effects.play(bonus, at: .zero, reduceMotion: false)
        try? await Task.sleep(for: NudgeMotion.bonusDelay)
        effects.sheet(open: false)
        for _ in 0..<200 where effects.behindSheet { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(effects.bonusBeat.map { $0 <= .now } == true)
    }

    /// Two keeps close together, the older answer last: the store keeps the newer total, which doesn't have the older
    /// answer's Kept your word bonus, yet the bonus still plays. Breaks if the header holds back stars the total never
    /// had, so the count drops (150 to 130) and climbs back as they land.
    @Test func aBonusTheTotalLeftOutNeverLowersTheCount() {
        let effects = DoneEffects()
        let bonus = TodayStore.Moment(bubbleId: "p1", kind: .keptYourWord(20), counted: false)
        effects.owe(bonus, reduceMotion: false)
        #expect(effects.owed == 0)
        effects.play(bonus, at: .zero, reduceMotion: false)
        #expect(effects.owed == 0)
    }
}

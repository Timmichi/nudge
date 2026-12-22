import Testing

@testable import Nudge

/// Spec 012: a swipe on a tray row never opens anything, and a tap is still a tap (from the PR #799 review).
struct SwipeTapsTests {
    /// Break: the first swipe's "no tap came" clearing the second one's, so the tap from the second swipe's lift opens
    /// the row's words or its details bubble.
    @Test func aQuickSecondSwipeStillDropsItsOwnLift() {
        var taps = SwipeTaps()
        taps.began()
        let first = taps.swipes
        // The second swipe starts before the first one's moment is up.
        taps.began()
        taps.noTap(after: first)
        let lift = taps.take()
        #expect(!lift)
    }

    /// Break: dropping every tap for a while after a swipe, so tapping the tick box or the words straight after a
    /// short swipe does nothing.
    @Test func aTapRightAfterTheLiftGoesThrough() {
        var taps = SwipeTaps()
        taps.began()
        let lift = taps.take()
        let tap = taps.take()
        #expect(!lift)
        #expect(tap)
    }

    /// Break: a swipe whose lift sent no tap (iOS cancelled it) eating the next real tap.
    @Test func aSwipeWithNoTapLeavesTheNextOne() {
        var taps = SwipeTaps()
        taps.began()
        taps.noTap(after: taps.swipes)
        let tap = taps.take()
        #expect(tap)
    }
}

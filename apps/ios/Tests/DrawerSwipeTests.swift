import CoreGraphics
import NudgeUI
import Testing

/// The drawer follows the finger and settles by the spec's thresholds (spec 009): open past 35% of its 280 pt travel
/// or on a fling past 70%; once open, it closes only when pushed past 30% or flung past 60%; only a sideways drag from
/// the left 20 pt opens it. Break: swapping the thresholds, a short flick snapping it open or shut, or a scroll near the
/// edge pulling the drawer, fails these.
struct DrawerSwipeTests {
    @Test func followsTheFinger() {
        #expect(DrawerSwipe.progress(open: false, drag: 0) == 0)
        #expect(DrawerSwipe.progress(open: false, drag: 140) == 0.5)
        #expect(DrawerSwipe.progress(open: false, drag: 900) == 1)
        #expect(DrawerSwipe.progress(open: true, drag: -70) == 0.75)
        #expect(DrawerSwipe.progress(open: true, drag: 50) == 1)
    }

    @Test func opensPastAThirdOrOnAFling() {
        #expect(!DrawerSwipe.opens(dragged: 90, predicted: 150))
        #expect(DrawerSwipe.opens(dragged: 100, predicted: 100))
        #expect(DrawerSwipe.opens(dragged: 40, predicted: 200))
    }

    @Test func closesPastAThirdOrOnAFling() {
        #expect(DrawerSwipe.staysOpen(dragged: -80, predicted: -150))
        #expect(!DrawerSwipe.staysOpen(dragged: -90, predicted: -90))
        #expect(!DrawerSwipe.staysOpen(dragged: -30, predicted: -170))
    }

    @Test func onlyASidewaysDragFromTheEdgeOpensIt() {
        #expect(DrawerSwipe.startsOpening(from: CGPoint(x: 10, y: 400), moved: CGSize(width: 12, height: 3)))
        #expect(!DrawerSwipe.startsOpening(from: CGPoint(x: 30, y: 400), moved: CGSize(width: 12, height: 3)))
        #expect(!DrawerSwipe.startsOpening(from: CGPoint(x: 10, y: 400), moved: CGSize(width: 4, height: 20)))
        #expect(!DrawerSwipe.startsOpening(from: CGPoint(x: 10, y: 400), moved: CGSize(width: -12, height: 0)))
    }

    // Break: judging the direction again at the end, so a swipe that drifts downward late shuts instead of opening.
    @Test func anAcceptedSwipeStaysAcceptedWhenItDriftsDown() {
        let start = CGPoint(x: 10, y: 400)
        let end = CGSize(width: 120, height: 140)
        var swipe = DrawerSwipe.Swipe()
        let accepted = swipe.moved(from: start, by: CGSize(width: 12, height: 3))
        let drifted = swipe.moved(from: start, by: end)
        let endedAccepted = swipe.ended(from: start, by: end)
        #expect(accepted && drifted && endedAccepted)
        #expect(DrawerSwipe.opens(dragged: end.width, predicted: end.width))
        // A drag that was never accepted, and doesn't look like one now, still leaves the drawer alone.
        var other = DrawerSwipe.Swipe()
        let otherAccepted = other.moved(from: CGPoint(x: 10, y: 300), by: end)
        #expect(!otherAccepted)
    }

    @Test func aCancelledSwipeIsForgotten() {
        let start = CGPoint(x: 10, y: 400)
        var swipe = DrawerSwipe.Swipe()
        let accepted = swipe.moved(from: start, by: CGSize(width: 12, height: 3))
        swipe.cancelled()
        // Later, a scroll down from the same spot.
        let scroll = swipe.moved(from: start, by: CGSize(width: 2, height: 140))
        let scrollEnded = swipe.ended(from: start, by: CGSize(width: 2, height: 140))
        #expect(accepted && !scroll && !scrollEnded)
    }

    @Test func anEndedSwipeIsForgottenToo() {
        let start = CGPoint(x: 10, y: 400)
        var swipe = DrawerSwipe.Swipe()
        _ = swipe.moved(from: start, by: CGSize(width: 12, height: 3))
        _ = swipe.ended(from: start, by: CGSize(width: 200, height: 10))
        let scroll = swipe.moved(from: start, by: CGSize(width: 2, height: 140))
        #expect(!scroll)
    }
}

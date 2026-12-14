import NudgeUI
import Testing

/// The drawer follows the finger and settles by the spec's thresholds (spec 009): open past 35% of its 280 pt travel
/// or on a fling past 70%; once open, it closes only when pushed past 30% or flung past 60%. Break: swapping the
/// thresholds, or a short flick snapping it open or shut, fails these.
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
}

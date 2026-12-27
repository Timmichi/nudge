import CoreGraphics
import Testing

@testable import Nudge

/// Spec 015 (Tim, 2026-12-24): a swipe on a note uncovers Delete and stops there.
struct NoteSwipeTests {
    /// Break: a long swipe carrying the row off the screen, as when it deleted by itself.
    @Test func aLongSwipeStopsAtDelete() {
        let far = NoteSwipe.offset(moved: -350, uncovered: false)
        #expect(far < -NoteSwipe.room && far > -2.2 * NoteSwipe.room)
        #expect(NoteSwipe.uncovers(at: far))
    }

    /// Break: a small slip of the finger leaving Delete showing, or a real swipe closing again.
    @Test func halfOfDeleteDecides() {
        #expect(!NoteSwipe.uncovers(at: NoteSwipe.offset(moved: -30, uncovered: false)))
        #expect(NoteSwipe.uncovers(at: NoteSwipe.offset(moved: -60, uncovered: false)))
    }

    /// Break: a row with Delete showing jumping back as the finger goes down, not closing when swiped back, or a swipe to
    /// the right moving a note out of its place.
    @Test func swipedBackItCloses() {
        #expect(NoteSwipe.offset(moved: 0, uncovered: true) == -NoteSwipe.room)
        #expect(!NoteSwipe.uncovers(at: NoteSwipe.offset(moved: 70, uncovered: true)))
        #expect(NoteSwipe.offset(moved: 200, uncovered: true) == 0)
        #expect(NoteSwipe.offset(moved: 40, uncovered: false) == 0)
    }
}

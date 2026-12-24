import CoreGraphics
import Testing

@testable import Nudge

/// Spec 012 (Tim, 2026-12-23): a drag that sets off up or down on a tray row scrolls the tray; only a sideways one
/// swipes the row.
struct SidewaysDragTests {
    /// Break: a row taking a drag that sets off up or down, so a long tray doesn't scroll under the finger.
    @Test(arguments: [
        CGPoint(x: 0, y: -12), CGPoint(x: 0, y: 12), CGPoint(x: 4, y: -12), CGPoint(x: -10, y: 10),
    ])
    func upOrDownIsLeftToTheScrolling(moved: CGPoint) {
        #expect(!SidewaysDrag.setsOffSideways(moved))
    }

    /// Break: a slightly slanted swipe scrolling the tray instead of ticking or deleting.
    @Test(arguments: [
        CGPoint(x: 12, y: 0), CGPoint(x: -12, y: 0), CGPoint(x: 12, y: 8), CGPoint(x: -12, y: -8),
    ])
    func sidewaysSwipesTheRow(moved: CGPoint) {
        #expect(SidewaysDrag.setsOffSideways(moved))
    }
}

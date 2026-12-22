import CoreGraphics
import Testing

@testable import Nudge

/// A tray row's details bubble hangs from its note mark (Tim, 2026-12-22: it opened over the row's words, shifted right,
/// its tail pointing nowhere near the mark). Break: the tail missing the mark, the bubble covering the row's words, or
/// the bubble running off the side for a mark near the right edge.
struct TrayPeekTests {
    /// A tray 370 wide; a row at the top with its mark after "10:32 AM · Rachel ·".
    private let width: CGFloat = 370
    private let row = CGRect(x: 0, y: 100, width: 370, height: 52)
    private let mark = CGRect(x: 178, y: 128, width: 22, height: 16)

    @Test func itsTailPointsAtTheMark() {
        let place = TrayPeek.place(row: row, mark: mark, width: width)
        #expect(place.origin.x + place.tailAt == mark.midX)
    }

    @Test func itHangsBelowTheRowsWords() {
        let place = TrayPeek.place(row: row, mark: mark, width: width)
        #expect(place.origin.y >= mark.maxY, "The bubble should start below the mark's line")
        #expect(place.origin.y <= row.maxY + 4, "and stay close under the row")
    }

    @Test func aMarkNearTheRightEdgeKeepsItInside() {
        let far = CGRect(x: 330, y: 128, width: 22, height: 16)
        let place = TrayPeek.place(row: row, mark: far, width: width)
        #expect(place.origin.x + 280 <= width, "The bubble should stay inside the tray")
        #expect(place.origin.x + place.tailAt == far.midX, "Its tail should still point at the mark")
    }
}

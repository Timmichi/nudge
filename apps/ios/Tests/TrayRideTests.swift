import CoreGraphics
import NudgeUI
import Testing

@testable import Nudge

/// Where the reminders tray sits while a row of it changes (spec 012, "Change it in the row").
struct TrayRideTests {
    /// The keyboard or the small tray up: the tray stays 8 points above it, and its glass goes on behind it, its foot
    /// still on Today's row. Break: sky and half a bubble between the two (Tim's screenshot, 2026-12-23).
    @Test(arguments: [0, 60] as [CGFloat])
    func itsGlassReachesBehindWhatItRidesOn(hanging: CGFloat) {
        let ride = TrayRide(onRow: 166, covered: 322, hanging: hanging)
        #expect(ride.lift == 322 + 8 + hanging)
        #expect(ride.lift - ride.reach == 166)
    }

    /// Large text, with Today's row almost as tall as the keyboard: the foot goes lower than the row. Break: the round
    /// corners of the two trays, with sky between them.
    @Test func overATallRowItsRoundCornersAreHiddenToo() {
        let ride = TrayRide(onRow: 300, covered: 310, hanging: 0)
        #expect(ride.lift == 318)
        #expect(ride.lift - ride.reach == 310 - 2 * NudgeRadius.card)
    }

    /// Nothing up, or a hardware keyboard that covers less than Today's row: it sits on the row, no taller.
    @Test(arguments: [nil, 0, 69] as [CGFloat?])
    func onTheRowItReachesNowhere(covered: CGFloat?) {
        let ride = TrayRide(onRow: 166, covered: covered, hanging: 0)
        #expect(ride.lift == 166)
        #expect(ride.reach == 0)
    }

    /// A hardware keyboard, and a details bubble hanging far below the tray: the tray rises for the bubble alone. Break:
    /// its glass over the action bar and tabs, which still show, taking their taps (from /code-review).
    @Test func aLongBubbleOverAHardwareKeyboardLeavesTheRowInSight() {
        let ride = TrayRide(onRow: 166, covered: 69, hanging: 120)
        // 69 + 8 + 120. Added up inside #expect they're a whole number, which never equals 197.0.
        #expect(ride.lift == 197)
        #expect(ride.reach == 0)
    }
}

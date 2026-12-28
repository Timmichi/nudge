import SwiftUI
import Testing

@testable import NudgeUI

/// The top of a friend's page (spec 003, "A friend's page"), drawn small at four steps of the swipe: the sheet down,
/// halfway, up, and at the top.
extension NudgeUISnapshotTests {
    /// Break: the name cut, wrapped or lost on its way up, two names at once, the face missing from the top, or the
    /// sheet's first parts out of order.
    @Test(arguments: FriendSkyStates.Which.allCases, [ColorScheme.light, .dark])
    func friendSky(_ which: FriendSkyStates.Which, _ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FriendSkyStates(which).environment(\.tabShown, false),
            named: "friend-sky-\(which)-\(scheme == .dark ? "dark" : "light")", scheme)
    }
}

struct SkySettleTests {
    /// "Letting go halfway settles on the nearer end." Break: the page resting between the two, or a scroll further
    /// down pulled back up.
    @Test(arguments: [(0, 0), (20, 0), (49, 0), (51, 100), (90, 100), (100, 100), (340, 340)])
    func restsAtOneEnd(_ letGoAt: CGFloat, _ rests: CGFloat) {
        #expect(SkySettle.settled(letGoAt) == rests)
    }
}

import NudgeUI
import SwiftUI
import Testing

/// The numbers at the top of a friend's page (spec 008, "On time"; board "Leo's page").
extension NudgeUISnapshotTests {
    /// Break: a number without what it counts, the star gone, a long name cut short, or an On time tile for a friend
    /// with nothing due yet.
    @Test(arguments: [ColorScheme.light, .dark])
    func friendNumbers(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FriendNumbersStates(), named: "friend-numbers-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the words cut short at a large text size.
    @Test func friendNumbersLargeText() async throws {
        try await assertSnapshot(
            FriendNumbersStates(), named: "friend-numbers-large-text", .light, typeSize: .accessibility2)
    }
}

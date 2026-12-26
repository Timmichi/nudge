import NudgeUI
import SwiftUI
import Testing

/// The parts drawn for due days, the paused flame and the smaller stars (spec 008; board "Flame rules, every step").
extension NudgeUISnapshotTests {
    /// Break: a tag losing its colour or words, the pips back beside it, a late line turning red, or a long name pushing
    /// its tag off the row.
    @Test(arguments: [ColorScheme.light, .dark])
    func friendTag(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(FriendTagStates(), named: "friend-tag-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a tag still beside the name where there's no room, or "On a break" cut short.
    @Test func friendTagLargeText() async throws {
        try await assertSnapshot(
            FriendTagStates(.two), named: "friend-tag-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: the label gone or cut short, the small line back under it, a stamp on a nudge with a label, the
    /// handshake gone from the promise, or "Up to" missing.
    @Test(arguments: [ColorScheme.light, .dark])
    func bubbleLabel(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            BubbleLabelStates(), named: "bubble-label-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a long name cut short or outside the bubble, or a suggestion over two lines.
    @Test func bubbleLabelLongName() async throws {
        try await assertSnapshot(BubbleLabelStates(.long), named: "bubble-label-long", .light)
    }
}

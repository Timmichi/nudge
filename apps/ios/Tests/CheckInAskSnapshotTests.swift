import NudgeUI
import SwiftUI
import Testing

/// The morning check-in's rows, top and flame line (spec 008, "The morning check-in"; board "How did yesterday go?").
extension NudgeUISnapshotTests {
    /// Break: a picked answer looking like the others, "Change" gone or away from what you said, a second question
    /// making its card taller than the first, the stars missing on what you did, or the letting-go line without its tint.
    @Test(arguments: [ColorScheme.light, .dark])
    func checkInAsk(_ scheme: ColorScheme) async throws {
        let mode = scheme == .dark ? "dark" : "light"
        try await assertSnapshot(CheckInAskStates(.opens, scrolls: false), named: "check-in-ask-opens-\(mode)", scheme)
        try await assertSnapshot(
            CheckInAskStates(.answered, scrolls: false), named: "check-in-ask-answered-\(mode)", scheme)
        try await assertSnapshot(CheckInAskStates(.away, scrolls: false), named: "check-in-ask-away-\(mode)", scheme)
    }

    /// Break: a long name pushing the answers after it out of sight, or a week's days squeezed until they're cut.
    @Test func checkInAskLongNames() async throws {
        try await assertSnapshot(CheckInAskStates(.long, scrolls: false), named: "check-in-ask-long", .light)
    }

    /// Break: words cut at a large text size.
    @Test func checkInAskLargeText() async throws {
        try await assertSnapshot(
            CheckInAskStates(.letGo, scrolls: false), named: "check-in-ask-large-text", .light,
            typeSize: .accessibility2)
        try await assertSnapshot(
            CheckInTop("How did yesterday go?", line: "What you did counts for yesterday."),
            named: "check-in-top-large-text-light", .light, typeSize: .accessibility2)
    }
}

import NudgeUI
import SwiftUI
import Testing

/// The parts of Notes as one running list (spec 015; board "Notes as one list", approved 2026-12-22).
extension NudgeUISnapshotTests {
    /// Break: a long note not cut at 3 lines with "More" under it, "More" on a short note, the dotted "+" of a note's
    /// own page showing here, or the line between two notes of one day gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(NoteRowStates(), named: "note-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the chips clipped instead of wrapping, or a note cut before its third line.
    @Test func noteRowLargeText() async throws {
        try await assertSnapshot(NoteRowStates(), named: "note-row-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: Everyone still dark while Noah is picked, no ring or bold name on Noah, or a long name wrapping.
    @Test(arguments: [ColorScheme.light, .dark])
    func friendFilter(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FriendFilterStates(), named: "friend-filter-\(scheme == .dark ? "dark" : "light")", scheme)
    }
}

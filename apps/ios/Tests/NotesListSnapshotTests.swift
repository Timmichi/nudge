import NudgeUI
import SwiftUI
import Testing

/// The parts of Notes as one running list (spec 015; board "Notes, every step", approved 2026-12-23).
extension NudgeUISnapshotTests {
    /// Break: a long note not cut at 3 lines with "More" under it, "More" on a short note, a name tag back under a note,
    /// a sixth face pushing the words aside, or the line between two notes of one day gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteRow(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(NoteRowStates(), named: "note-row-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the date clipped instead of wrapping, or a note cut before its third line.
    @Test func noteRowLargeText() async throws {
        try await assertSnapshot(NoteRowStates(), named: "note-row-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: an example stretched across the page, or its words cut.
    @Test(arguments: [ColorScheme.light, .dark])
    func noteExamples(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NoteExamplesStates(), named: "note-examples-\(scheme == .dark ? "dark" : "light")", scheme)
    }
}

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

    /// Break: "New note" losing its words or its pencil, the folded one still showing words, or the two at different
    /// heights. The glass isn't drawn off screen.
    @Test(arguments: [ColorScheme.light, .dark])
    func newNoteButton(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NewNoteButtonStates(), named: "new-note-button-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the words growing out of the button at a large text size.
    @Test func newNoteButtonLargeText() async throws {
        try await assertSnapshot(
            NewNoteButtonStates(), named: "new-note-button-large-text", .light, typeSize: .accessibility5)
    }

    /// Break: "Saved" showing before the note is on the server or moving the day when it does, Done away from the right
    /// edge, or the mic away from the left one.
    @Test(arguments: [ColorScheme.light, .dark])
    func writingBar(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            WritingBarStates(), named: "writing-bar-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a long day pushed off the page by "Saved", or "Done" growing out of its glass.
    @Test func writingBarLargeText() async throws {
        try await assertSnapshot(
            WritingBarStates(), named: "writing-bar-large-text", .light, typeSize: .accessibility5)
    }
}

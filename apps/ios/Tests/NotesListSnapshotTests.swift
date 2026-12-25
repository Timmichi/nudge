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

    /// Break: a short note's preview taller than its words, a very long one cut without fading, or the day moving when
    /// there are no faces.
    @Test(arguments: [ColorScheme.light, .dark])
    func notePreview(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            NotePreviewStates(), named: "note-preview-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The largest text on a small phone. Break: the day or the words of a preview cut instead of wrapping.
    @Test func notePreviewLargeText() async throws {
        try await assertSnapshot(
            NotePreviewStates().frame(width: 300), named: "note-preview-large-text", .light, typeSize: .accessibility5)
    }

    /// Break: the list's words showing through a held note, as they do through the list's own card in dark.
    @Test(arguments: [ColorScheme.light, .dark])
    func notePreviewHidesTheList(_ scheme: ColorScheme) throws {
        let note = NotePreview(day: "Today", words: "Noah got the job").frame(width: 300)
        let image = try #require(ImageRenderer(content: note.environment(\.colorScheme, scheme)).cgImage)
        var pixel: [UInt8] = [0, 0, 0, 0]
        let one = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        // The whole note drawn on one pixel, so a see-through part anywhere shows.
        try #require(one).draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[3] == 255)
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

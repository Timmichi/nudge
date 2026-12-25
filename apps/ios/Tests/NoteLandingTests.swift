import Testing

@testable import Nudge

/// Where a new note's page leaves you (spec 015, "One running list"): on Notes with the note at its top, or where you
/// were if it has no words. Done and back are in `NotesJourneyTests`; a swipe back never reaches either.
@MainActor @Suite(.serialized) struct NoteLandingTests {
    /// A blank page opened from Today.
    private func opened() async throws -> (NoteOnScreen, NotePageStore) {
        let screen = try await NoteOnScreen()
        let page = screen.notes.newPage()
        screen.opened.page = page
        return (screen, page)
    }

    // Break: a swipe back landing you on Today, with the note out of sight.
    @Test func swipedBackFromANewNoteIsAtTheTopOfNotes() async throws {
        let (screen, page) = try await opened()
        defer { screen.window.isHidden = true }
        page.type("Noah called")
        try await screen.swipeBack()
        #expect(screen.chrome.tab == .notes)
        #expect(screen.chrome.notesAdded == 1)
        guard case .loaded(let list) = screen.notes.state else { throw NotLoaded() }
        #expect(list.notes.first?.lines.map(\.text) == ["Noah called"])
    }

    // Break: a page left without words, or with them all erased after a swipe that turned round, taking you to Notes.
    @Test(arguments: [false, true]) func swipedBackFromAnEmptyOneYouAreWhereYouWere(erased: Bool) async throws {
        let (screen, page) = try await opened()
        defer { screen.window.isHidden = true }
        if erased {
            page.type("Noah called")
            try await screen.swipeBackAndTurnRound()
            #expect(screen.chrome.tab == .notes)
            page.type("")
        }
        try await screen.swipeBack()
        #expect(screen.chrome.tab == .today)
    }

    private struct NotLoaded: Error {}
}

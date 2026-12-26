import SwiftUI

/// What a page over the tabs needs to open a note on its own page, or the box to tell Nudge something: a friend's page
/// has both. Set once on the app's NavigationStack.
struct NotePages {
    let list: NoteListStore
    let speaking: Speaking?
    let chrome: ChromeState
    let keyboard: EarlyKeyboard

    /// A note left has something to say that only Notes shows: "Deleted" with Undo, words or a delete that didn't get
    /// through, or the crisis screen.
    @MainActor func speaks(of note: String) -> Bool {
        list.message != nil || list.crisisShown || list.unsaved.contains { $0.id == note }
    }

    @MainActor func page(_ note: NotePageStore, friends: FriendsStore, photos: ContactPhotos) -> some View {
        NotePageView(
            store: note, list: list, friends: friends, photos: photos, speaking: speaking, chrome: chrome,
            keyboard: keyboard
        )
        .id(note.id)
        // Nothing here is its row, so it comes in from the side, as a friend's page does.
        .environment(\.noteZoom, nil)
    }
}

extension EnvironmentValues {
    /// Nil where there's nothing to open (previews).
    @Entry var notePages: NotePages?
}

import NudgeUI
import SwiftUI

// Each tab's page as `HomeView` mounts it. HomeView's body runs again on every tab change, sheet and pill, and the
// pages' actions are closures, which SwiftUI can't compare, so it rebuilt all four pages each time (22 to 55 ms in a
// Debug build, found on #779). Each page here is equal to the last one unless something it shows changed, so it's
// rebuilt only then. What a page reads from a store it reads in its own body, so a change there still updates it. The
// actions are left out of `==`: they only reach the same stores and HomeView's own state.

/// Today's page.
struct TodayTab: View, Equatable {
    let today: TodayStore
    let friends: FriendsStore
    let checkIn: CheckInStore
    let flameScreens: FlameScreens
    let chrome: ChromeState
    let photos: ContactPhotos
    /// Bumped by HomeView to load Today again.
    let refresh: Int
    let reduceMotion: Bool
    let onMenu: () -> Void
    let addFriend: (String) -> Void

    var body: some View {
        TodayScreen(
            store: today, photos: photos, refresh: refresh, onMenu: onMenu,
            onAddFriend: {
                withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.select(.friends) }
                addFriend("")
            },
            toAnswer: (count: checkIn.left, open: { checkIn.shown = true }),
            checkInOpen: checkIn.shown, checkInFirst: checkIn.mayOpen, flameScreens: flameScreens,
            friendName: { id in friends.all.first { $0.id == id }?.firstName }
        )
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.today === b.today && a.friends === b.friends && a.checkIn === b.checkIn
            && a.flameScreens === b.flameScreens && a.chrome === b.chrome && a.photos === b.photos
            && a.refresh == b.refresh && a.reduceMotion == b.reduceMotion
    }
}

/// Coming up's page.
struct ComingUpTab: View, Equatable {
    let comingUp: ComingUpStore
    let friends: FriendsStore
    let today: TodayStore
    let photos: ContactPhotos

    var body: some View {
        ComingUpView(
            store: comingUp, photos: photos,
            friend: { id in friends.all.first { $0.id == id } },
            today: { day },
            onOpen: { today.sheet = .card(.edit($0)) },
            openRepeat: openRepeat,
            onOpenReminder: { today.editFromComingUp($0) })
    }

    private func openRepeat(_ item: RepeatItem) -> (() -> Void)? {
        guard item.isPromise else {
            let made = (today.board?.reminders ?? []) + comingUp.reminders
            return item.reminderCard(made: made, today: day).map { card in { today.editFromComingUp(card) } }
        }
        let people = item.friendIds.compactMap { id in friends.all.first { $0.id == id } }
        return item.card(made: today.promises + comingUp.promises, friends: people, today: day)
            .map { card in { today.sheet = .card(.edit(card)) } }
    }

    private var day: String { today.board?.days.first?.date ?? NudgeDay.of(.now) }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.comingUp === b.comingUp && a.friends === b.friends && a.today === b.today && a.photos === b.photos
    }
}

/// Friends' page.
struct FriendsTab: View, Equatable {
    let friends: FriendsStore
    let comingUp: ComingUpStore
    let today: TodayStore
    let photos: ContactPhotos
    /// The add-a-friend sheet, starting with a name (what was typed in search) or nothing.
    let addFriend: (String) -> Void

    var body: some View {
        FriendsView(
            store: friends, photos: photos, repeating: comingUp.repeating, flame: today.flameNow, onAdd: addFriend,
            onPromise: { friend in
                today.sheet = .card(
                    .new([.init(id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open")]))
            },
            onReminder: { friend in today.newReminder(onToday: false, friendId: friend.id) })
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.friends === b.friends && a.comingUp === b.comingUp && a.today === b.today && a.photos === b.photos
    }
}

/// Notes' page.
struct NotesTab: View, Equatable {
    let notes: NoteListStore
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Opens a new note that starts with these words.
    let write: (String) -> Void
    /// Opens a note on its own page.
    let open: (Note) -> Void
    /// Opens it with the keyboard up.
    let edit: (Note) -> Void

    var body: some View {
        NoteListView(store: notes, friends: friends, photos: photos, write: write, onOpen: open, onEdit: edit)
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.notes === b.notes && a.friends === b.friends && a.photos === b.photos
    }
}

import NudgeUI
import SwiftUI

/// "Who else?", the friend list on a promise (Tim, 2026-12-23; board "Exploring · everyone on a promise", phone 4): your
/// friends, A to Z, with search, a round tick on everyone who's on it, and "Done · 3 of 5". At most 5 (the server's
/// limit); on its day the friends already on it stay (a person can be added, not swapped).
struct FriendPicker: View {
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Friends that can't be taken off (on its day).
    let locked: Set<String>
    /// Leaves without saving the ticks.
    let back: SheetBack
    let done: ([PromiseItem.Friend]) -> Void
    @State private var chosen: [PromiseItem.Friend]
    @State private var search = ""

    static let most = 5

    init(
        friends: FriendsStore, photos: ContactPhotos, chosen: [PromiseItem.Friend], locked: Set<String>,
        back: SheetBack, done: @escaping ([PromiseItem.Friend]) -> Void
    ) {
        self.friends = friends
        self.photos = photos
        self.locked = locked
        self.back = back
        self.done = done
        _chosen = State(initialValue: chosen)
    }

    /// Everyone whose name has what was typed, A to Z by name.
    private var shown: [FriendItem] {
        let typed = search.trimmingCharacters(in: .whitespaces)
        return friends.all.filter { typed.isEmpty || $0.fullName.localizedCaseInsensitiveContains(typed) }
            .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    var body: some View {
        NudgeSheet(title: "Who else?", back: back) {
            SearchField("Search friends", text: $search)
            if !shown.isEmpty { FieldGroup { ForEach(shown) { row($0) } } }
        } footer: {
            NudgeButton(chosen.isEmpty ? "Pick a friend" : "Done · \(chosen.count) of \(Self.most)") { done(chosen) }
                .disabled(chosen.isEmpty)
        }
        .task { if friends.all.isEmpty { await friends.load() } }
    }

    private func row(_ friend: FriendItem) -> some View {
        let picked = chosen.contains { $0.id == friend.id }
        return FriendPickRow(
            Bubble.Person(name: friend.fullName, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
            picked: picked
        ) {
            if picked {
                chosen.removeAll { $0.id == friend.id }
            } else {
                chosen.append(
                    PromiseItem.Friend(
                        id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open"))
            }
        }
        .disabled(picked ? locked.contains(friend.id) : chosen.count >= Self.most)
    }
}

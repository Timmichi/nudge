import NudgeUI
import SwiftUI

/// Who a promise is with, picked from your friends (board "Exploring · F4 promises", a, round 2 option 3, from ＋ Add
/// at the end of its row of faces): a search, every friend with a round check, and "Done · Sam & Priya". At most 5 (the
/// server's limit); on its day the friends already on it stay (a person can be added, not swapped). A reminder is for
/// one friend or Just me (`most` 1): tapping another friend picks them in place of the first.
struct FriendPicker: View {
    let friends: FriendsStore
    let photos: ContactPhotos
    /// Friends that can't be taken off (on its day).
    let locked: Set<String>
    let title: String
    let most: Int
    /// What Done says with nobody picked: "Just me" on a reminder. nil on a promise, which needs a friend: Done waits.
    let nobody: String?
    let done: ([PromiseItem.Friend]) -> Void
    let cancel: () -> Void
    @State private var chosen: [PromiseItem.Friend]
    @State private var search = ""

    static let most = 5

    init(
        friends: FriendsStore, photos: ContactPhotos, chosen: [PromiseItem.Friend], locked: Set<String>,
        title: String = "Who is it with?", most: Int = Self.most, nobody: String? = nil,
        done: @escaping ([PromiseItem.Friend]) -> Void, cancel: @escaping () -> Void
    ) {
        self.friends = friends
        self.photos = photos
        self.locked = locked
        self.title = title
        self.most = most
        self.nobody = nobody
        self.done = done
        self.cancel = cancel
        _chosen = State(initialValue: chosen)
    }

    /// Everyone whose name has what was typed, A to Z by name.
    private var shown: [FriendItem] {
        let typed = search.trimmingCharacters(in: .whitespaces)
        return friends.all.filter { typed.isEmpty || $0.fullName.localizedCaseInsensitiveContains(typed) }
            .sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
    }

    var body: some View {
        NudgeSheet(eyebrow: title) {
            SearchField("Search friends", text: $search)
            ForEach(shown) { friend in
                let picked = chosen.contains { $0.id == friend.id }
                FriendPickRow(
                    Bubble.Person(
                        name: friend.fullName, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
                    picked: picked
                ) {
                    let person = PromiseItem.Friend(
                        id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open")
                    if picked {
                        chosen.removeAll { $0.id == friend.id }
                    } else if most == 1 {
                        chosen = [person]
                    } else {
                        chosen.append(person)
                    }
                }
                .disabled(picked ? locked.contains(friend.id) : most > 1 && chosen.count >= most)
            }
        } footer: {
            let who = chosen.isEmpty ? nobody : PromiseItem.joined(chosen.map { plainName($0.shortName) })
            NudgeButton(who.map { "Done · \($0)" } ?? "Pick a friend", systemImage: "checkmark") { done(chosen) }
                .disabled(who == nil)
            NudgeButton("Cancel", kind: .quiet, action: cancel)
        }
        .task { if friends.all.isEmpty { await friends.load() } }
    }
}

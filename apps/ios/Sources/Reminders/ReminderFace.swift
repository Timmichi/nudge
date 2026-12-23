import Foundation

/// Whose face is on the reminder card. It follows the words (`NamedFriend`) until you say otherwise: × takes a friend
/// off for as long as the words still name them, and a friend the card was opened with stays until ×. It keeps the
/// friend's id, so renaming them changes nothing here.
struct ReminderFace: Equatable {
    private(set) var friendId: String?
    /// The card was opened with this friend, and it isn't because the words named them.
    private var given: String?
    /// Taken off with ×, and still in the words.
    private var removed: Set<String> = []
    /// A saved reminder's own words, until friends have been read once.
    private var saved: String?

    /// A new card: `friendId` from a friend's menu or a nudge; nil from ＋ Reminder.
    init(friendId: String? = nil) {
        self.friendId = friendId
        given = friendId
    }

    /// A card on a reminder already made, with its words as saved. One saved with nobody stays so for the same words.
    init(friendId: String?, savedWords: String) {
        self.init(friendId: friendId)
        saved = savedWords
    }

    /// The words changed, or friends were read.
    mutating func read(_ words: String, friends: [FriendItem]) {
        guard !friends.isEmpty else { return }
        let named = NamedFriend(in: words, friends: friends)
        if let saved {
            let before = NamedFriend(in: saved, friends: friends)
            if friendId == nil { removed = before.anyone }
            if given == before.only { given = nil }
            self.saved = nil
        }
        removed.formIntersection(named.anyone)
        // Deleted meanwhile: nobody to be about.
        if let id = given, !friends.contains(where: { $0.id == id }) { given = nil }
        friendId = given ?? named.only.flatMap { removed.contains($0) ? nil : $0 }
    }

    /// Each change to the words, without waiting for a pause: a friend no longer named isn't taken off any more. Read
    /// only at a pause, clearing the words and typing "Call Sam" at once kept Sam off.
    mutating func typed(_ words: String, friends: [FriendItem]) {
        guard !removed.isEmpty, !friends.isEmpty else { return }
        removed.formIntersection(NamedFriend(in: words, friends: friends).anyone)
    }

    /// ×: nobody, however long the words stay as they are.
    mutating func remove(_ words: String, friends: [FriendItem]) {
        removed = NamedFriend(in: words, friends: friends).anyone
        given = nil
        friendId = nil
    }
}

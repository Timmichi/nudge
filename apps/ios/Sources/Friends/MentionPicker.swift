import NudgeUI
import SwiftUI

/// The list on @ over a box you write in (specs/015-notes, "Picking a friend with @"). The box says who's listed with
/// `words.listed`, so it can put away what the list covers.
struct MentionPicker: View {
    @Binding var words: MentionedText
    @Binding var cursor: NSRange
    let listed: MentionedText.Listed
    let friends: [FriendItem]
    let photos: ContactPhotos
    let onSoftPage: Bool
    let tallest: CGFloat

    var body: some View {
        MentionList(friends: listed.friends.map(face), onSoftPage: onSoftPage, tallest: tallest) { id in
            guard let friend = friends.first(where: { $0.id == id }),
                let after = words.pick(friend, for: listed.asked, among: friends)
            else { return }
            cursor = NSRange(location: after, length: 0)
        }
    }

    private func face(_ friend: FriendItem) -> ClosestFaces.Friend {
        .init(
            id: friend.id,
            person: Bubble.Person(
                name: friend.fullName, shortName: MentionedText.shown(friend, among: friends),
                photo: photos.photo(for: friend.contactId)))
    }
}

extension MentionedText {
    /// What the list shows, and the @ it's for.
    struct Listed {
        let asked: Asked
        let friends: [FriendItem]
    }

    /// The friends to list for the @ at the cursor, or nil for no list: something is selected, nobody matches, or
    /// `most` friends are picked already.
    func listed(at cursor: NSRange, among friends: [FriendItem], atMost most: Int) -> Listed? {
        // A letter deleted at the end reaches the words before the cursor does.
        guard cursor.length == 0, friendIds.count < most, let asked = asked(at: min(cursor.location, end.location))
        else { return nil }
        let found = Self.matching(asked.typed, among: friends)
        return found.isEmpty ? nil : Listed(asked: asked, friends: found)
    }
}

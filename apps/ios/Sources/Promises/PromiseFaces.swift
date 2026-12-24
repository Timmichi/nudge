import NudgeUI
import SwiftUI

/// Everyone on a made promise, as the row of faces under its title (spec F4, "Everyone on a promise"; Tim,
/// 2026-12-21): who can come off, and the faces.
enum PromiseFaces {
    /// Someone who's on it and has to stay: from its day on everyone, even a friend added today, as the server refuses it
    /// (`lockedOnItsDay`); any day, someone whose part is answered. The friend list shows them ticked and locked.
    /// - Parameters:
    ///   - savedFriends: who was on it when the card opened, with their parts.
    ///   - fromItsDay: today is its day, or after it.
    static func stays(_ id: String, savedFriends: [PromiseItem.Friend], fromItsDay: Bool) -> Bool {
        fromItsDay || savedFriends.contains { $0.id == id && $0.state != "open" }
    }

    /// A tap on this face offers Remove. The only friend on a promise stays: a promise always has someone.
    static func removable(
        _ id: String, friendIds: [String], savedFriends: [PromiseItem.Friend], fromItsDay: Bool
    ) -> Bool {
        friendIds.contains(id) && friendIds.count > 1 && !stays(id, savedFriends: savedFriends, fromItsDay: fromItsDay)
    }

    /// The row's faces: the friends on it, in its order, with ↻ on those whose rhythm keeping it renews.
    static func faces(
        _ friends: [PromiseItem.Friend], renewing: Set<String>, photo: (String?) -> Image?
    ) -> [FaceRow.Face] {
        friends.map {
            FaceRow.Face(
                id: $0.id,
                person: Bubble.Person(name: $0.shortName, shortName: $0.shortName, photo: photo($0.contactId)),
                renews: renewing.contains($0.id))
        }
    }
}

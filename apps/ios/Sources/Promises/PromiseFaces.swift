import NudgeUI
import SwiftUI

/// Everyone on a made promise, as the row of faces under its title (spec F4, "Everyone on a promise"; Tim,
/// 2026-12-21): who can come off, and the faces.
enum PromiseFaces {
    /// A tap on this face offers Remove. The only friend on a promise stays: a promise always has someone. From its day
    /// on nobody comes off, even a friend added today, as the server refuses it (`lockedOnItsDay`); any day, nor does
    /// someone whose part is answered.
    /// - Parameters:
    ///   - savedFriends: who was on it when the card opened, with their parts.
    ///   - fromItsDay: today is its day, or after it.
    static func removable(
        _ id: String, friendIds: [String], savedFriends: [PromiseItem.Friend], fromItsDay: Bool
    ) -> Bool {
        guard friendIds.contains(id), friendIds.count > 1, !fromItsDay else { return false }
        return savedFriends.first { $0.id == id }.map { $0.state == "open" } ?? true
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

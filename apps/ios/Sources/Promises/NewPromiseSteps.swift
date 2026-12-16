import NudgeUI
import SwiftUI

/// Who a new promise is for, under its title (`specs/014-quick-promise`, points 2 to 4): the faces, Me first, then
/// your friends in the Friends tab's order, and one line under them. While nothing is picked the title is the name
/// filter.
struct NewPromiseWho: View {
    let who: WhoPick
    /// What's typed in the title while choosing.
    let typed: String
    let people: [Person]
    let photos: ContactPhotos
    let onTap: (String) -> Void

    var body: some View {
        let shown = who.shown(people.map { (id: $0.id, name: $0.fullName) }, typed: typed)
        let ringed = who.ringed(shown)
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            // Picking a face leaves the keyboard up (spec 014, point 4).
            FacePicker(faces: shown.map { face($0, ringed: ringed) }, onTap: onTap).keepsKeyboard()
            Text(line(ringed: ringed)).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
    }

    /// Someone who can be on it: a friend from the Friends tab, or one already on it whom the list lacks.
    struct Person {
        let id: String
        /// "Sam", or "Sam K." when two friends are called Sam.
        let name: String
        let fullName: String
        let contactId: String?
    }

    private func face(_ id: String, ringed: String?) -> FacePicker.Face {
        let state: FacePicker.Face.State =
            who.picked.contains(id)
            ? .picked
            : id == ringed ? .ringed : id != WhoPick.me && who.friendIds.count >= FriendPicker.most ? .full : .plain
        let friend = people.first { $0.id == id }
        return .init(
            id: id,
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            }, state: state)
    }

    /// "Tap a face or type a name. Return picks Me." while choosing; then who sees it.
    private func line(ringed: String?) -> String {
        if who.choosing {
            guard let ringed else { return "Nobody by that name. Tap a face." }
            let name = ringed == WhoPick.me ? "Me" : people.first { $0.id == ringed }?.name ?? ""
            return "Tap a face or type a name. Return picks \(name)."
        }
        return who.friendIds.isEmpty
            ? "Stars for you. The streak is for friends." : "Only you see this. Nobody on it is told."
    }
}

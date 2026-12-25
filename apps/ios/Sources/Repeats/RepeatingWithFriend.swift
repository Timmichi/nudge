import NudgeUI
import SwiftUI

/// "Repeating with Noah" on a friend's page: everything that repeats with them, in the rows of Coming up's Repeating
/// card (specs/016-repeats, rule 9). With none, or before they're read, nothing.
struct RepeatingWithFriend: View {
    let friend: FriendItem
    let store: FriendsStore
    let photos: ContactPhotos

    var body: some View {
        if let repeats = store.repeats[friend.id], !repeats.isEmpty {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("Repeating with \(plainName(friend.name))").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityAddTraits(.isHeader)
                FieldGroup {
                    let today = NudgeDay.of(.now)
                    ForEach(repeats) { item in
                        RepeatItemRow(
                            item: item, today: today, friend: { id in store.all.first { $0.id == id } }, photos: photos)
                    }
                }
            }
        }
    }
}

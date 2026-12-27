import NudgeUI
import SwiftUI

/// The small tray, in the keyboard's place, that changes a tray row's due day and pings, or who it's for (spec 012,
/// "Change it in the row"): the bar says what's changing and what it was; × leaves it as it was, ✓ saves. The row stays
/// in view above it, with the reminders tray riding on it as on the keyboard.
enum RowPicking {
    case due(DuePicking)
    /// Who it's for, as picked so far: nil for Just me.
    case who(ReminderItem, friendId: String?)

    var reminder: ReminderItem {
        switch self {
        case .due(let due): due.reminder
        case .who(let reminder, _): reminder
        }
    }

    /// The reminder as its row shows it, with what's picked so far.
    var shown: ReminderItem {
        switch self {
        case .due(let due): due.shown
        case .who(let reminder, _): reminder
        }
    }
}

/// What the bottom draws in the keyboard's place while a row's due day or who changes. Sent up from the tray, which
/// knows the reminder, to the bottom, which knows where the screen ends.
struct TrayPicker {
    /// Changes when another row or part opens, so the tray slides in again.
    let id: String
    let view: AnyView

    struct Key: PreferenceKey {
        static var defaultValue: TrayPicker? { nil }

        static func reduce(value: inout TrayPicker?, nextValue: () -> TrayPicker?) {
            value = value ?? nextValue()
        }
    }
}

/// The row a small tray opens for comes clear of the list's soft edges, as on the smallest iPhones it can sit half in
/// one, and does again when what's picked makes it taller (large text), and when the small tray leaves the list less
/// room. A row already clear stays where it is.
struct PickingInView: ViewModifier {
    /// The reminder being changed; nil with no small tray open.
    let row: ReminderItem?

    func body(content: Content) -> some View {
        ScrollViewReader { list in
            content.onChange(of: row) { show(in: list) }
                .onScrollGeometryChange(for: CGSize.self, of: \.containerSize) { _, _ in show(in: list) }
        }
    }

    private func show(in list: ScrollViewProxy) {
        guard let row else { return }
        withAnimation(NudgeMotion.keyboard()) { list.scrollTo(Room.ID(row: row.id)) }
    }

    /// Goes behind each row, reaching past it as far as the list's edges dissolve: what has to be in view.
    struct Room: View {
        struct ID: Hashable { let row: String }

        let row: String

        var body: some View { Color.clear.padding(.vertical, -SoftEdge.depth).id(ID(row: row)) }
    }
}

struct RowPickerView: View {
    @Binding var picking: RowPicking
    /// The reminder's words, as its row has them.
    let what: String
    /// Your friends, for who it's for.
    let friends: [FriendItem]
    let photos: ContactPhotos
    /// The days another date of its repeat is on; nil for one that doesn't repeat.
    let isTaken: ((String) -> Bool)?
    let cancel: () -> Void
    let keep: () -> Void

    var body: some View {
        switch picking {
        case .due(let due):
            DueTray(
                due: Binding {
                    if case .due(let now) = picking { now } else { due }
                } set: {
                    picking = .due($0)
                }, what: what, isTaken: isTaken, cancel: cancel, keep: keep)
        case .who(let reminder, let friendId):
            PickerTray(
                title: "Changing who it's for", detail: "Was \(name(reminder.friendId))",
                height: PickerTray<EmptyView>.keyboardHeight, cancel: cancel, keep: keep
            ) {
                who(friendId) { picking = .who(reminder, friendId: $0) }
            }
        }
    }

    private func name(_ friendId: String?) -> String {
        guard let friendId else { return "Just me" }
        return friends.first { $0.id == friendId }.map { plainName($0.name) } ?? "a friend"
    }

    /// Me, then your friends; one at a time.
    private func who(_ friendId: String?, pick: @escaping (String?) -> Void) -> some View {
        let me = FacePicker.Face(id: WhoPick.me, person: nil, state: friendId == nil ? .picked : .plain)
        let faces = friends.map { friend in
            FacePicker.Face(
                id: friend.id,
                person: Bubble.Person(
                    name: friend.fullName, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
                state: friend.id == friendId ? .picked : .plain)
        }
        return FacePicker(faces: [me] + faces) { pick($0 == WhoPick.me ? nil : $0) }
    }
}

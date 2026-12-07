import NudgeUI
import SwiftUI

/// The sheets a friend's row opens (spec F2, flow 3; frames Friend/rhythm and Friend/remove): change the rhythm, edit
/// the name and birthday, take a break, or remove them.
enum FriendSheet: Identifiable {
    case rhythm(FriendItem)
    case edit(FriendItem)
    case takeBreak(FriendItem)
    case remove(FriendItem)

    var id: String {
        switch self {
        case .rhythm(let friend): "rhythm-\(friend.id)"
        case .edit(let friend): "edit-\(friend.id)"
        case .takeBreak(let friend): "break-\(friend.id)"
        case .remove(let friend): "remove-\(friend.id)"
        }
    }
}

/// One sheet's frame: the question, its answers, an error line if the server said no, and the main button, which
/// waits for the server and closes the sheet when it said yes.
private struct FriendSheetFrame<Content: View>: View {
    let eyebrow: String
    let title: String
    let button: String
    var kind = NudgeButton.Kind.main
    var cancel = "Cancel"
    var enabled = true
    let save: () async -> Bool
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var isSaving = false
    @State private var failed = false

    var body: some View {
        NudgeSheet(eyebrow: eyebrow) {
            Text(title).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            // Locked while saving, so what's saved is what's shown (from CodeRabbit).
            content().disabled(isSaving)
            if failed {
                Text("Couldn't save that. Try again.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton(button, kind: kind, isLoading: isSaving) {
                guard !isSaving else { return }
                isSaving = true
                failed = false
                Task {
                    if await save() { close() } else { failed = true }
                    isSaving = false
                }
            }
            .disabled(!enabled)
            NudgeButton(cancel, kind: .quiet, action: close).disabled(isSaving)
        }
        .interactiveDismissDisabled(isSaving)
    }
}

struct RhythmSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let close: () -> Void
    @State private var days: Int?

    init(friend: FriendItem, store: FriendsStore, close: @escaping () -> Void) {
        self.friend = friend
        self.store = store
        self.close = close
        _days = State(initialValue: friend.rhythmDays)
    }

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Rhythm · \(friend.name)", title: "How often do you want to catch up?", button: "Save",
            save: save, close: close
        ) {
            RhythmPicker(days: $days)
            Text("A new rhythm counts from your last catch-up.").font(NudgeFont.text)
                .foregroundStyle(NudgeColor.inkSoft)
        }
    }

    private func save() async -> Bool {
        days == friend.rhythmDays ? true : await store.change(friend.id, .init(rhythmDays: .some(days)))
    }
}

struct EditFriendSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let close: () -> Void
    @State private var name: String
    @State private var birthday: FriendItem.Birthday?

    init(friend: FriendItem, store: FriendsStore, close: @escaping () -> Void) {
        self.friend = friend
        self.store = store
        self.close = close
        _name = State(initialValue: friend.firstName)
        _birthday = State(initialValue: friend.birthday)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Edit · \(friend.name)", title: friend.name, button: "Save",
            enabled: !trimmed.isEmpty && trimmed.count <= 60, save: save, close: close
        ) {
            NudgeField("Name") { TextField("Their name", text: $name).textContentType(.name) }
            BirthdayField(birthday: $birthday)
        }
    }

    /// Sends only what changed.
    private func save() async -> Bool {
        var change = FriendsStore.Change()
        if trimmed != friend.firstName { change.firstName = trimmed }
        if birthday != friend.birthday { change.birthday = .some(birthday) }
        if change.firstName == nil && change.birthday == nil { return true }
        return await store.change(friend.id, change)
    }
}

/// Take a break (specs/003-friends): no nudges, the rhythm stops, pips stay as they are; they wait folded at the bottom
/// of the list.
struct BreakSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    /// After the server took the break, before the sheet closes.
    var taken: () -> Void = {}
    let close: () -> Void
    /// Days from today, or nil for "Until I'm ready".
    @State private var length: Int? = 14

    private static let lengths: [(title: String, days: Int?)] = [
        ("2 weeks", 14), ("A month", 30), ("3 months", 90), ("Until I'm ready", nil),
    ]

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Take a break · \(friend.name)", title: "Take a break from \(friend.name)?",
            button: "Take a break", save: save, close: close
        ) {
            ForEach(Self.lengths, id: \.title) { option in
                ChoiceCard(option.title, selected: length == option.days) { length = option.days }
            }
            Text(
                "No nudges and no rhythm while you're on a break, and their pips stay as they are. Everything else is "
                    + "kept, and only you can see it."
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        }
    }

    private func save() async -> Bool {
        guard await store.takeBreak(friend.id, until: Self.until(length)) else { return false }
        taken()
        return true
    }

    /// The day the break ends, "YYYY-MM-DD", or nil for "Until I'm ready". Gregorian, like the server's dates, whatever
    /// calendar the phone uses, in the phone's time zone (from CodeRabbit).
    static func until(_ days: Int?, from today: Date = .now) -> String? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        guard let days, let end = gregorian.date(byAdding: .day, value: days, to: today) else { return nil }
        let parts = gregorian.dateComponents([.year, .month, .day], from: end)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

struct RemoveFriendSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let close: () -> Void

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Remove · \(friend.name)", title: "Remove \(friend.name)?", button: "Remove \(friend.name)",
            kind: .danger, cancel: "Cancel, keep \(friend.name)", save: remove, close: close
        ) {
            Text(
                "This deletes \(friend.name) and your history together: stars, catch-ups, past promises and tagged "
                    + "note lines. It can't be undone."
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        }
    }

    private func remove() async -> Bool { await store.delete(friend.id) }
}

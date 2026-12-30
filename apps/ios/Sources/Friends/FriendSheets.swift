import NudgeUI
import SwiftUI

/// The sheets a friend's row opens (spec F2, flow 3; frames Friend/rhythm and Friend/remove): change the rhythm, edit
/// the name and birthday, take a break, or remove them; and "We caught up" (spec F4).
enum FriendSheet: Identifiable {
    case caughtUp(FriendItem)
    case rhythm(FriendItem)
    case hopes(FriendItem)
    case edit(FriendItem)
    case takeBreak(FriendItem)
    case remove(FriendItem)

    var id: String {
        switch self {
        case .caughtUp(let friend): "caught-up-\(friend.id)"
        case .rhythm(let friend): "rhythm-\(friend.id)"
        case .hopes(let friend): "hopes-\(friend.id)"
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
        NudgeSheet(eyebrow: eyebrow, title: title) {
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
        .nudgeSheetStaysOpen(isSaving)
    }
}

/// Change how often you want to catch up (spec "Screens" 5): the six choices, Any rhythm and No rhythm, and how many
/// nudges about them a day (specs/006-nudges, "Screens" 2). A line above Save says what the rhythm will do, from the
/// server's rhythm choices.
struct RhythmSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let flame: FlameNow
    let close: () -> Void
    @State private var days: Int?
    @State private var nudgesADay: Int
    @State private var choices: [RhythmChoice]?
    /// The choices couldn't be read (offline, or the server said no): the rule in general instead.
    @State private var unread = false

    init(friend: FriendItem, store: FriendsStore, flame: FlameNow, close: @escaping () -> Void) {
        self.friend = friend
        self.store = store
        self.flame = flame
        self.close = close
        // A rhythm waiting for the next catch-up is the one you chose last, so it starts picked.
        _days = State(initialValue: friend.nextRhythm ?? friend.rhythmDays)
        _nudgesADay = State(initialValue: friend.nudgesADay)
    }

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Rhythm · \(name)", title: "How often do you want to catch up?", button: "Save",
            enabled: line?.noChange != true || nudgesADay != current.nudgesADay, save: save, close: close
        ) {
            RhythmPicker(days: $days)
            SettingsGroup {
                SettingsChoiceRow(
                    "Nudges a day",
                    subtitle: "At most this many about \(name) on one day. On \(name)'s due day, "
                        + "\u{201C}Catch up with \(name)\u{201D} always shows.",
                    options: [(1, "1"), (2, "2"), (3, "3")], selection: $nudgesADay)
            }
            if let line {
                ResultLine(line.title, detail: line.detail ?? cost, systemImage: line.systemImage)
                    .animation(nil, value: line)
            } else if unread, let cost {
                ResultLine(cost, systemImage: "flame")
            } else if unread {
                ResultLine("More often starts now; less often after your next catch-up.")
            }
        }
        .task {
            // The list read again alongside, so "no change" compares with the rhythm the server has now.
            async let fresh: Void = store.load()
            choices = await store.rhythmChoices(friend.id)
            unread = choices == nil
            await fresh
        }
    }

    private var name: String { plainName(friend.name) }

    /// The friend as the list has them now, which may be newer than when the sheet opened.
    private var current: FriendItem { store.all.first { $0.id == friend.id } ?? friend }

    /// What picking No rhythm costs your flame; nil when they have none already.
    private var cost: String? {
        guard days == nil, (current.nextRhythm ?? current.rhythmDays) != nil else { return nil }
        return FlameWarning.words(for: current, flame: flame)
    }

    /// What Save would do with the choice picked; nil until the choices are read.
    private var line: RhythmLine.Words? {
        guard let choice = choices?.first(where: { $0.rhythm == days }) else { return nil }
        return RhythmLine.words(
            for: choice, rhythm: current.rhythmDays, nextRhythm: current.nextRhythm, name: name)
    }

    private func save() async -> Bool {
        var change = FriendsStore.Change()
        if days != (current.nextRhythm ?? current.rhythmDays) { change.rhythmDays = .some(days) }
        if nudgesADay != current.nudgesADay { change.nudgesADay = nudgesADay }
        guard change.rhythmDays != nil || change.nudgesADay != nil else { return true }
        return await store.change(friend.id, change)
    }
}

/// Change what you'd like with them (specs/019-first-setup, screen 7). The overnight ideas go by it; the rhythm doesn't
/// move.
struct HopesSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let close: () -> Void
    @State private var picked: Set<Hope>

    init(friend: FriendItem, store: FriendsStore, close: @escaping () -> Void) {
        self.friend = friend
        self.store = store
        self.close = close
        _picked = State(initialValue: Set(friend.hopes))
    }

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Pick any that fit", title: "What would you like with \(plainName(friend.name))?", button: "Save",
            save: save, close: close
        ) {
            ForEach(Hope.care, id: \.self) { hope in
                ChoiceCard(
                    hope.withFriend,
                    // The setup's own line says "more often", and here the rhythm doesn't move.
                    subtitle: hope == .closer ? "Ideas for more time together" : hope.whatItMeans,
                    selected: picked.contains(hope)
                ) {
                    picked.formSymmetricDifference([hope])
                }
            }
        }
    }

    private func save() async -> Bool {
        await store.change(friend.id, .init(hopes: Hope.care.filter(picked.contains)))
    }
}

/// Editing a friend: their name parts and birthday. Without a photo it suggests adding one (board "Exploring · adding a
/// friend: names and contact photo"; the friend's page comes later, so the suggestion lives here for now). A friend
/// typed in by hand is first linked to their contact.
struct EditFriendSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let photos: ContactPhotos
    let close: () -> Void
    @State private var firstName: String
    @State private var middleName: String
    @State private var lastName: String
    @State private var contactId: String?
    /// The linked contact can't be read (Contacts not allowed, or not shared with Nudge), so its photo won't show.
    @State private var linkedUnreadable = false
    /// Add a photo while it runs; stopped when the sheet closes, so no contact card opens behind it.
    @State private var photoTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @State private var birthday: FriendItem.Birthday?
    @State private var pronouns: FriendItem.Pronouns?

    init(friend: FriendItem, store: FriendsStore, photos: ContactPhotos, close: @escaping () -> Void) {
        self.friend = friend
        self.store = store
        self.photos = photos
        self.close = close
        _firstName = State(initialValue: friend.firstName)
        _middleName = State(initialValue: friend.middleName ?? "")
        _lastName = State(initialValue: friend.lastName ?? "")
        _contactId = State(initialValue: friend.contactId)
        _birthday = State(initialValue: friend.birthday)
        _pronouns = State(initialValue: friend.pronouns)
    }

    private var first: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Edit · \(plainName(friend.name))", title: friend.fullName, button: "Save",
            // Each name stops at the server's 60 (`NameField`).
            enabled: !first.isEmpty, save: save, close: close
        ) {
            if linkedUnreadable {
                UnreadableContactNote()
            } else if !photos.hasPhoto(contactId) {
                PhotoSuggestion(firstName: first.isEmpty ? friend.firstName : first, name: "\(first) \(lastName)") {
                    photoTask = Task { await addPhoto() }
                }
            }
            NudgeField("First name") {
                NameField(text: $firstName) {
                    TextField("First name", text: $firstName).textContentType(.givenName)
                }
            }
            NudgeField("Middle name") {
                NameField(text: $middleName) {
                    TextField("Optional", text: $middleName).textContentType(.middleName)
                }
            }
            NudgeField("Last name") {
                NameField(text: $lastName) {
                    TextField("Optional", text: $lastName).textContentType(.familyName)
                }
            }
            BirthdayField(birthday: $birthday)
            PronounsField(pronouns: $pronouns)
        }
        .task { await checkLink() }
        .onDisappear { photoTask?.cancel() }
        // Back from Settings, where Contacts may have been allowed or turned off: check the link again.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await checkLink() } }
        }
    }

    /// Whether Nudge can read the linked contact, and its photo as it is now in Contacts.
    private func checkLink() async {
        guard let id = contactId else { return }
        let readable = await Task.detached { ContactAccess.canRead(id) }.value
        guard contactId == id else { return }
        linkedUnreadable = !readable
        if readable { await photos.load([id]) }
    }

    /// Opens their contact card to add a photo. A friend not linked yet is first found in Contacts; if that contact
    /// already has a photo, linking it is enough.
    private func addPhoto() async {
        if let contactId {
            await ContactCard.open(contactId)
            await photos.load([contactId])
            return
        }
        await ContactAccess.askIfNeeded()
        guard let picked = await ContactPicker.pick() else { return }
        contactId = picked.id
        await checkLink()
        if !Task.isCancelled && !linkedUnreadable && !photos.hasPhoto(picked.id) {
            await ContactCard.open(picked.id)
            await photos.load([picked.id])
        }
    }

    /// Sends only what changed; with nothing changed, the sheet closes and nothing is sent.
    private func save() async -> Bool {
        let edited = FriendsStore.Change.editing(
            friend, firstName: firstName, middleName: middleName, lastName: lastName, contactId: contactId,
            birthday: birthday, pronouns: pronouns)
        guard let change = edited else { return true }
        return await store.change(friend.id, change)
    }
}

/// Take a break (specs/003-friends): no nudges and no due day; they wait folded at the bottom of the list. From a friend
/// who is due or late it puts your flame out, and the sheet says so.
struct BreakSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let flame: FlameNow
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
            eyebrow: "Take a break · \(plainName(friend.name))", title: "Take a break from \(plainName(friend.name))?",
            button: "Take a break", save: save, close: close
        ) {
            ForEach(Self.lengths, id: \.title) { option in
                ChoiceCard(option.title, selected: length == option.days) { length = option.days }
            }
            Text(
                "No nudges and no due days while you're on a break. Everything else is kept, and only you can see it."
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            if let cost = FlameWarning.words(for: friend, flame: flame) { ResultLine(cost, systemImage: "flame") }
        }
    }

    private func save() async -> Bool {
        guard await store.takeBreak(friend.id, until: Self.until(length, today: flame.today)) else { return false }
        taken()
        return true
    }

    /// The day the break ends, "YYYY-MM-DD", or nil for "Until I'm ready". Counted from Nudge's today, as the server does.
    static func until(_ days: Int?, today: String?, now: Date = .now) -> String? {
        days.map { LocalDay.adding($0, to: CheckInStore.today(shown: today, now: now)) }
    }
}

struct RemoveFriendSheet: View {
    let friend: FriendItem
    let store: FriendsStore
    let flame: FlameNow
    let close: () -> Void

    var body: some View {
        FriendSheetFrame(
            eyebrow: "Remove · \(name)", title: "Remove \(name)?", button: "Remove \(name)",
            kind: .danger, cancel: "Cancel, keep \(name)", save: remove, close: close
        ) {
            Text(
                "\(name) and your history together (catch-ups, past promises and tagged note lines) go to "
                    + "Settings → Recently deleted for 30 days, and you can bring them back from there. Your stars stay."
            )
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            if let cost = FlameWarning.words(for: friend, flame: flame) { ResultLine(cost, systemImage: "flame") }
        }
    }

    /// The name in the sheet's sentences: "Remove Ingrid?" for a friend saved as "Ingrid ❤️".
    private var name: String { plainName(friend.name) }

    private func remove() async -> Bool { await store.delete(friend.id) }
}

import NudgeUI
import SwiftUI

/// Adding a friend (spec F2, flow 1; board "Exploring · adding a friend: names and contact photo"): from Contacts or
/// by typing a first and last name, then "How close are you?", which fills in a rhythm you can change, then an
/// optional birthday and pronouns. The answer to "How close" isn't kept; only the rhythm is (specs/003-friends). Someone with the same
/// contact or whole name in Recently deleted is asked about first: "Bring back your history with Sam?"
struct AddFriendSheet: View {
    let photos: ContactPhotos
    /// Adds them; `true` adds them as someone new even if they match a friend in Recently deleted.
    let add: (FriendsStore.NewFriend, Bool) async -> FriendsStore.Added
    /// Brings a friend back from Recently deleted, linking the contact picked here if they have none.
    let restore: (String, String?) async -> Bool
    /// The friend added or brought back, just before the sheet closes.
    let added: (String) -> Void
    let close: () -> Void
    @State private var firstName: String
    @State private var middleName = ""
    /// Set when a contact with a middle name is picked, so the box stays while it's being cleared.
    @State private var showsMiddle = false
    /// A picked contact is being read: Next waits, so the name and the link always belong to the same person.
    @State private var choosing = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastName: String
    @State private var picked: PickedContact?
    /// Whether Nudge can read the picked contact again later; if not, their photo won't show after today.
    @State private var pickedReadable = true
    @State private var askingCloseness = false
    @State private var closeness: Int?
    @State private var rhythmDays: Int?
    @State private var choosingRhythm = false
    @State private var birthday: FriendItem.Birthday?
    @State private var pronouns: FriendItem.Pronouns?
    @State private var isAdding = false
    @State private var failed = false
    /// The friend in Recently deleted this one matches, while asking whether to bring them back.
    @State private var deletedMatch: String?
    @FocusState private var nameFocused: Bool

    /// - Parameter name: what was typed in search; "Noah Lee" starts as first name Noah, last name Lee.
    init(
        name: String, photos: ContactPhotos,
        add: @escaping (FriendsStore.NewFriend, Bool) async -> FriendsStore.Added,
        restore: @escaping (String, String?) async -> Bool, added: @escaping (String) -> Void = { _ in },
        close: @escaping () -> Void
    ) {
        let words = name.split(separator: " ", maxSplits: 1).map(String.init)
        _firstName = State(initialValue: words.first ?? "")
        _lastName = State(initialValue: words.count > 1 ? words[1] : "")
        self.photos = photos
        self.add = add
        self.restore = restore
        self.added = added
        self.close = close
    }

    private var first: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Each name stops at the server's 60 (`TypedLimit.name`), so a first name is all Next needs.
    private var namesFit: Bool { !first.isEmpty }
    /// The contact's photo as it is now: read again after "Add a photo".
    /// Read from Contacts when Nudge can (so a photo removed there is gone here too); otherwise the one handed over.
    private var photo: Image? { pickedReadable ? photos.photo(for: picked?.id) : picked?.photo }

    var body: some View {
        Group {
            if let deletedMatch {
                bringBackStep(deletedMatch)
            } else if askingCloseness {
                closenessStep
            } else {
                nameStep
            }
        }
        .nudgeSheetStaysOpen(isAdding)
    }

    private var nameStep: some View {
        NudgeSheet(eyebrow: picked == nil ? "Add a friend" : "From Contacts") {
            if let picked {
                pickedHeader(picked)
            } else {
                Text("Who do you want to keep up with?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                ChoiceCard("Add from Contacts", subtitle: "Fills in their name, birthday and photo", selected: false) {
                    Task { await pickContact() }
                }
                Text("or type their name").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: NudgeSpace.s) {
                NudgeField("First name") {
                    NameField(text: $firstName) {
                        TextField("First name", text: $firstName).textContentType(.givenName).submitLabel(.next)
                            .focused($nameFocused).onSubmit(next)
                    }
                }
                if showsMiddle {
                    NudgeField("Middle") {
                        NameField(text: $middleName) {
                            TextField("Middle", text: $middleName).textContentType(.middleName)
                        }
                    }
                }
                NudgeField("Last name") {
                    NameField(text: $lastName) {
                        TextField("Optional", text: $lastName).textContentType(.familyName).onSubmit(next)
                    }
                }
            }
            if !first.isEmpty {
                Text(
                    picked == nil
                        ? "Shows as \(first) in Nudge. Add the rest any time."
                        : "Shows as \(first) in Nudge. The photo stays up to date from Contacts."
                )
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
        } footer: {
            NudgeButton("Next", action: next).disabled(!namesFit || choosing)
            if picked == nil {
                NudgeButton("Cancel", kind: .quiet, action: close)
            } else {
                NudgeButton("Pick someone else", kind: .quiet) { Task { await pickContact() } }
            }
        }
        .onAppear { nameFocused = firstName.isEmpty && picked == nil }
        // Back from Settings, where Contacts may have been allowed: check the picked contact again.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let id = picked?.id else { return }
            Task {
                let readable = await Task.detached { ContactAccess.canRead(id) }.value
                guard picked?.id == id else { return }
                pickedReadable = readable
                await photos.load([id])
            }
        }
    }

    /// The picked contact: their face and full name, then the photo suggestion when there's no photo.
    @ViewBuilder private func pickedHeader(_ picked: PickedContact) -> some View {
        HStack(spacing: NudgeSpace.m) {
            FriendFace(name: "\(picked.firstName) \(picked.lastName)", photo: photo, size: 64)
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(
                    [picked.firstName, picked.middleName, picked.lastName].filter { !$0.isEmpty }.joined(separator: " ")
                )
                .font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                Text(
                    birthday.map { "Birthday \(BirthdayField.words($0)) · from Contacts" } ?? "No birthday in Contacts"
                )
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        if !pickedReadable {
            UnreadableContactNote()
        } else if photo == nil {
            PhotoSuggestion(
                firstName: first.isEmpty ? picked.firstName : first,
                name: "\(picked.firstName) \(picked.lastName)"
            ) {
                Task {
                    await ContactCard.open(picked.id)
                    await photos.load([picked.id])
                }
            }
        }
    }

    /// Asks for Contacts once (so photos can be read later), then shows iOS's contact picker and fills in what it
    /// hands over. Cancelling keeps what was there.
    private func pickContact() async {
        // One pick at a time, so an older pick still being read can't replace a newer one.
        guard !choosing else { return }
        await ContactAccess.askIfNeeded()
        guard let contact = await ContactPicker.pick() else { return }
        // The keyboard goes away so the picked contact and the photo suggestion are in view.
        nameFocused = false
        choosing = true
        let readable = await Task.detached { ContactAccess.canRead(contact.id) }.value
        if readable { await photos.load([contact.id]) }
        picked = contact
        pickedReadable = readable
        choosing = false
        firstName = contact.firstName
        middleName = contact.middleName
        showsMiddle = !contact.middleName.isEmpty
        lastName = contact.lastName
        birthday = contact.birthday
        // Picked for the person before; Contacts never fills it in (specs/003-friends, "Pronouns").
        pronouns = nil
    }

    private var closenessStep: some View {
        NudgeSheet(eyebrow: "Adding \(first)", title: "How close are you with \(first)?") {
            // The answers stay as they were sent while adding, so what's saved is what's shown (from CodeRabbit).
            Group {
                ForEach(Array(Rhythm.closeness.enumerated()), id: \.offset) { index, answer in
                    ChoiceCard(answer.title, subtitle: answer.subtitle, selected: closeness == index) {
                        closeness = index
                        rhythmDays = answer.days
                    }
                }
                if closeness != nil {
                    NudgeField("Rhythm") {
                        HStack {
                            Text("Catch up: \(Rhythm.words(rhythmDays).lowercased())")
                            Spacer()
                            Button(choosingRhythm ? "Done" : "Change") { choosingRhythm.toggle() }
                                .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                        }
                    }
                    if choosingRhythm { RhythmPicker(days: $rhythmDays) }
                    Text("Closeness only suggests a rhythm. Change it here or any time.")
                        .font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    BirthdayField(birthday: $birthday)
                    PronounsField(pronouns: $pronouns)
                }
            }
            .disabled(isAdding)
            if failed {
                Text("Couldn't add \(first). Try again.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Add \(first)", systemImage: "person.badge.plus", isLoading: isAdding) {
                guard !isAdding else { return }
                isAdding = true
                failed = false
                Task {
                    switch await add(newFriend, false) {
                    case .added(let id): finish(id)
                    case .inRecentlyDeleted(let id): deletedMatch = id
                    case .failed: failed = true
                    }
                    isAdding = false
                }
            }
            .disabled(closeness == nil)
            NudgeButton("Back", kind: .quiet) { askingCloseness = false }.disabled(isAdding)
        }
    }

    private var newFriend: FriendsStore.NewFriend {
        FriendsStore.NewFriend(
            firstName: first, middleName: middleName, lastName: lastName, contactId: picked?.id, rhythmDays: rhythmDays,
            birthday: birthday, pronouns: pronouns)
    }

    /// The same contact or whole name is in Recently deleted (no frame drawn; built like the other sheets): bring
    /// them back with everything of theirs, or add them as someone new.
    private func bringBackStep(_ id: String) -> some View {
        NudgeSheet(
            eyebrow: "Adding \(first)", title: "Bring back your history with \(first)?",
            message: "\(first) is in Recently deleted, with your catch-ups, promises and notes together. Bring them "
                + "back as they were, rhythm and birthday too, or start fresh as someone new."
        ) {
            if failed {
                Text("Couldn't do that. Try again.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Bring back \(first)", systemImage: "arrow.uturn.backward", isLoading: isAdding) {
                answer { await restore(id, picked?.id) ? id : nil }
            }
            NudgeButton("Start fresh", kind: .outlined) {
                answer { if case .added(let id) = await add(newFriend, true) { id } else { nil } }
            }
            .disabled(isAdding)
            NudgeButton("Back", kind: .quiet) { deletedMatch = nil }.disabled(isAdding)
        }
    }

    private func finish(_ id: String) {
        added(id)
        close()
    }

    /// Runs one answer to "Bring back your history?", closing the sheet once it has the friend's id.
    private func answer(_ run: @escaping () async -> String?) {
        guard !isAdding else { return }
        isAdding = true
        failed = false
        Task {
            if let id = await run() { finish(id) } else { failed = true }
            isAdding = false
        }
    }

    private func next() {
        guard namesFit else { return }
        askingCloseness = true
    }
}

/// Under a contact Nudge can't read again (Contacts not allowed, or not shared with Nudge): its photo won't show later.
struct UnreadableContactNote: View {
    var body: some View {
        Text("Nudge can't see this contact, so the photo won't show later. Allow Contacts for Nudge in Settings.")
            .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        NudgeButton("Open Settings", kind: .quiet) { ContactAccess.openSettings() }
    }
}

/// The rhythm choices as pills, two a row (frame Friend/rhythm), plus No rhythm and any number of days.
struct RhythmPicker: View {
    @Binding var days: Int?

    var body: some View {
        VStack(spacing: NudgeSpace.s) {
            Grid(horizontalSpacing: NudgeSpace.s, verticalSpacing: NudgeSpace.s) {
                ForEach(0..<(Rhythm.choices.count / 2), id: \.self) { row in
                    GridRow {
                        ForEach(Rhythm.choices[(row * 2)...(row * 2 + 1)], id: \.self) { choice in
                            ChoicePill(Rhythm.words(choice), selected: days == choice) { days = choice }
                        }
                    }
                }
            }
            NudgeField("Any rhythm") {
                Stepper(value: Binding(get: { days ?? 21 }, set: { days = $0 }), in: 1...365) {
                    Text(Rhythm.words(days ?? 21))
                }
            }
            ChoicePill("No rhythm", selected: days == nil) { days = nil }
        }
    }
}

/// Optional pronouns, the last row on Add a friend and Edit friend (specs/003-friends, "Pronouns"; board "Exploring ·
/// pronouns on a friend"): three pills, none picked to start. Tapping the picked one again clears it.
/// From the second-largest ordinary text size up they stack, so every choice stays on one line.
struct PronounsField: View {
    @Binding var pronouns: FriendItem.Pronouns?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NudgeField("Pronouns") {
            let layout =
                typeSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: NudgeSpace.s)) : AnyLayout(HStackLayout(spacing: NudgeSpace.s))
            layout {
                ForEach(FriendItem.Pronouns.allCases, id: \.self) { choice in
                    ChoicePill(choice.words, selected: pronouns == choice) {
                        pronouns = Self.tapping(choice, picked: pronouns)
                    }
                }
            }
            .padding(.top, NudgeSpace.xs)
        }
    }

    /// What's picked after tapping `choice`: that one, or nothing when it was already picked.
    static func tapping(_ choice: FriendItem.Pronouns, picked: FriendItem.Pronouns?) -> FriendItem.Pronouns? {
        picked == choice ? nil : choice
    }
}

/// An optional birthday: month and day, and the year if you know it (specs/003-friends, question E).
struct BirthdayField: View {
    @Binding var birthday: FriendItem.Birthday?

    var body: some View {
        NudgeField("Birthday") {
            if let birthday {
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    HStack {
                        Picker("Month", selection: part(\.month, birthday)) {
                            ForEach(1...12, id: \.self) { Text(Self.months[$0 - 1]).tag($0) }
                        }
                        Picker("Day", selection: part(\.day, birthday)) {
                            ForEach(1...Self.days(in: birthday.month), id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                    .pickerStyle(.menu).tint(NudgeColor.ink)
                    TextField("Year, if you know it", value: year(birthday), format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                    Button("Remove birthday") { self.birthday = nil }
                        .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                }
            } else {
                Button("Add a birthday") { birthday = .init(month: 1, day: 1, year: nil) }
                    .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
            }
        }
    }

    /// "Mar 14" or "Mar 14, 1998", for the line under a picked contact.
    static func words(_ birthday: FriendItem.Birthday) -> String {
        let month = String(months[birthday.month - 1].prefix(3))
        return birthday.year.map { "\(month) \(birthday.day), \($0)" } ?? "\(month) \(birthday.day)"
    }

    /// Month names from the Gregorian calendar, which is what the server's months are, in the phone's language: a
    /// phone set to another calendar would otherwise name a different month (from CodeRabbit).
    private static let months: [String] = {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.locale = .current
        return gregorian.monthSymbols
    }()

    /// Feb 29 only exists in some years, so February offers it and the server refuses it for a year without one.
    private static func days(in month: Int) -> Int { [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1] }

    private func part(_ key: KeyPath<FriendItem.Birthday, Int>, _ current: FriendItem.Birthday) -> Binding<Int> {
        Binding {
            current[keyPath: key]
        } set: { value in
            let month = key == \.month ? value : current.month
            let day = min(key == \.day ? value : current.day, Self.days(in: month))
            birthday = .init(month: month, day: day, year: current.year)
        }
    }

    private func year(_ current: FriendItem.Birthday) -> Binding<Int?> {
        Binding {
            current.year
        } set: {
            birthday = .init(month: current.month, day: current.day, year: $0)
        }
    }
}

/// A name typed when adding or editing a friend: it stops at 60 characters, as the server keeps, with "9 left" beside
/// it from 50 on (beside, so the box never grows as you type and stays level with the next name's). Before, a longer
/// name greyed out Next with nothing saying why (text-field sweep, 2026-12-22).
struct NameField<Field: View>: View {
    @Binding var text: String
    @ViewBuilder let field: Field

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
            field.limited($text, to: .name)
            LimitCounter(text: text, limit: .name).fixedSize()
        }
    }
}

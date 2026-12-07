import NudgeUI
import SwiftUI

/// Adding a friend (spec F2, flow 1; board "Exploring · adding a friend: names and contact photo"): their first and
/// last name, then "How close are you?", which fills in a rhythm you can change, then an
/// optional birthday. The answer to "How close" isn't kept; only the rhythm is (specs/003-friends).
struct AddFriendSheet: View {
    let add: (FriendsStore.NewFriend) async -> Bool
    let close: () -> Void
    @State private var firstName: String
    @State private var lastName: String
    @State private var askingCloseness = false
    @State private var closeness: Int?
    @State private var rhythmDays: Int?
    @State private var choosingRhythm = false
    @State private var birthday: FriendItem.Birthday?
    @State private var isAdding = false
    @State private var failed = false
    @FocusState private var nameFocused: Bool

    /// - Parameter name: what was typed in search; "Noah Lee" starts as first name Noah, last name Lee.
    init(
        name: String, add: @escaping (FriendsStore.NewFriend) async -> Bool,
        close: @escaping () -> Void
    ) {
        let words = name.split(separator: " ", maxSplits: 1).map(String.init)
        _firstName = State(initialValue: words.first ?? "")
        _lastName = State(initialValue: words.count > 1 ? words[1] : "")
        self.add = add
        self.close = close
    }

    private var first: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var namesFit: Bool { !first.isEmpty && [firstName, lastName].allSatisfy { $0.count <= 60 } }

    var body: some View {
        Group {
            if askingCloseness { closenessStep } else { nameStep }
        }
        .interactiveDismissDisabled(isAdding)
    }

    private var nameStep: some View {
        NudgeSheet(eyebrow: "Add a friend") {
            Text("Who do you want to keep up with?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            HStack(spacing: NudgeSpace.s) {
                NudgeField("First name") {
                    TextField("First name", text: $firstName).textContentType(.givenName).submitLabel(.next)
                        .focused($nameFocused).onSubmit(next)
                }
                NudgeField("Last name") {
                    TextField("Optional", text: $lastName).textContentType(.familyName).onSubmit(next)
                }
            }
            if !first.isEmpty {
                Text("Shows as \(first) in Nudge. Add the rest any time.")
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
        } footer: {
            NudgeButton("Next", action: next).disabled(!namesFit)
            NudgeButton("Cancel", kind: .quiet, action: close)
        }
        .onAppear { nameFocused = firstName.isEmpty }
    }

    private var closenessStep: some View {
        NudgeSheet(eyebrow: "Adding \(first)") {
            Text("How close are you with \(first)?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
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
                                .font(NudgeFont.label).foregroundStyle(NudgeColor.blueText)
                        }
                    }
                    if choosingRhythm { RhythmPicker(days: $rhythmDays) }
                    Text("Closeness only suggests a rhythm. Change it here or any time.")
                        .font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                    BirthdayField(birthday: $birthday)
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
                    let friend = FriendsStore.NewFriend(
                        firstName: first, lastName: lastName, rhythmDays: rhythmDays, birthday: birthday)
                    if await add(friend) { close() } else { failed = true }
                    isAdding = false
                }
            }
            .disabled(closeness == nil)
            NudgeButton("Back", kind: .quiet) { askingCloseness = false }.disabled(isAdding)
        }
    }

    private func next() {
        guard namesFit else { return }
        askingCloseness = true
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
                        .font(NudgeFont.label).foregroundStyle(NudgeColor.blueText)
                }
            } else {
                Button("Add a birthday") { birthday = .init(month: 1, day: 1, year: nil) }
                    .font(NudgeFont.label).foregroundStyle(NudgeColor.blueText)
            }
        }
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

import NudgeUI
import SwiftUI

/// Adding a friend (spec F2, flow 1; frames Friends/search and Sheet/add-friend · how close): their name, then "How
/// close are you?", which fills in a rhythm you can change, then an optional birthday. The answer to "How close" isn't
/// kept; only the rhythm is (specs/003-friends).
struct AddFriendSheet: View {
    let add: (_ name: String, _ rhythmDays: Int?, _ birthday: FriendItem.Birthday?) async -> Bool
    let close: () -> Void
    @State private var name: String
    @State private var askingCloseness = false
    @State private var closeness: Int?
    @State private var rhythmDays: Int?
    @State private var choosingRhythm = false
    @State private var birthday: FriendItem.Birthday?
    @State private var isAdding = false
    @State private var failed = false
    @FocusState private var nameFocused: Bool

    init(
        name: String, add: @escaping (String, Int?, FriendItem.Birthday?) async -> Bool, close: @escaping () -> Void
    ) {
        _name = State(initialValue: name)
        self.add = add
        self.close = close
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if askingCloseness { closenessStep } else { nameStep }
        }
        .interactiveDismissDisabled(isAdding)
    }

    private var nameStep: some View {
        NudgeSheet(eyebrow: "Add a friend") {
            Text("Who do you want to keep up with?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            NudgeField("Name") {
                TextField("Their name", text: $name).textContentType(.name).submitLabel(.next)
                    .focused($nameFocused).onSubmit(next)
            }
            Text("Just a name for now. They show as a ghost until they join Nudge.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        } footer: {
            NudgeButton("Next", action: next).disabled(trimmed.isEmpty || trimmed.count > 60)
            NudgeButton("Cancel", kind: .quiet, action: close)
        }
        .onAppear { nameFocused = name.isEmpty }
    }

    private var closenessStep: some View {
        NudgeSheet(eyebrow: "Adding \(trimmed)") {
            Text("How close are you with \(trimmed)?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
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
                Text("Couldn't add \(trimmed). Try again.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Add \(trimmed)", systemImage: "person.badge.plus", isLoading: isAdding) {
                guard !isAdding else { return }
                isAdding = true
                failed = false
                Task {
                    if await add(trimmed, rhythmDays, birthday) { close() } else { failed = true }
                    isAdding = false
                }
            }
            .disabled(closeness == nil)
            NudgeButton("Back", kind: .quiet) { askingCloseness = false }.disabled(isAdding)
        }
    }

    private func next() {
        guard !trimmed.isEmpty, trimmed.count <= 60 else { return }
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

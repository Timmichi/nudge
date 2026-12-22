import SwiftUI

/// Who a reminder is for: one friend, or Just me (spec F11a; one friend per reminder in v1).
public enum ReminderFor: Sendable {
    case friend(Bubble.Person)
    case justMe

    /// The card's eyebrow: "New reminder · Noah", or "New reminder · Just me".
    public var eyebrow: String {
        switch self {
        case .friend(let person): "New reminder · \(person.calledBy)"
        case .justMe: "New reminder · Just me"
        }
    }
}

/// The reminder card's fields (spec F11a; frames `Sheet/new-reminder · for a friend` and `Tell/news · reminder card`):
/// WHAT, DETAILS, REMIND ME (its pings, "+ Add another time"), WHEN IT HAPPENS (optional, for reference) and who it's
/// for. No Counts as and no place. Repeats comes with regular promises (F12), so it isn't here yet. Made by hand it sits
/// in a `NudgeSheet` with `ReminderCardButtons` as its footer; the chat (F9) shows the same fields and buttons.
/// The rows are drawn only: each tap goes to its closure, and the screen opens the picker.
public struct ReminderFields<What: View, Details: View>: View {
    let what: What
    let details: Details
    let pings: [String]
    let happens: String?
    let who: ReminderFor
    let changePing: (Int?) -> Void
    let addPing: () -> Void
    let changeHappens: () -> Void
    let changeWho: () -> Void

    init(
        pings: [String], happens: String?, who: ReminderFor, changePing: @escaping (Int?) -> Void,
        addPing: @escaping () -> Void, changeHappens: @escaping () -> Void, changeWho: @escaping () -> Void,
        what: What, details: Details
    ) {
        self.what = what
        self.details = details
        self.pings = pings
        self.happens = happens
        self.who = who
        self.changePing = changePing
        self.addPing = addPing
        self.changeHappens = changeHappens
        self.changeWho = changeWho
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            NudgeField("What") { what }
            NudgeField("Details") { details }
            remindMe
            Button(action: changeHappens) {
                LabelledBox("When it happens", trailing: "Optional") {
                    Text(happens ?? "Add a day").foregroundStyle(happens == nil ? NudgeColor.quiet : NudgeColor.ink)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Optional. The day it happens. It doesn't send a ping.")
            Button(action: changeWho) { whoRow }.buttonStyle(.plain)
        }
    }

    /// One line per ping; with one, "Change" sits on the label's line, as drawn. With No day yet, that line says so and
    /// there's nothing to add another to.
    private var remindMe: some View {
        let changeFirst = { changePing(pings.isEmpty ? nil : 0) }
        return LabelledBox("Remind me", trailing: pings.count > 1 ? nil : "Change", action: changeFirst) {
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                ForEach(Array((pings.isEmpty ? ["No day yet"] : pings).enumerated()), id: \.offset) { index, ping in
                    Button {
                        changePing(pings.isEmpty ? nil : index)
                    } label: {
                        HStack {
                            Text(ping).foregroundStyle(NudgeColor.ink)
                            Spacer(minLength: NudgeSpace.s)
                            if pings.count > 1 {
                                Text("Change").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Change this time")
                }
                if !pings.isEmpty {
                    Button(action: addPing) {
                        Text("+ Add another time").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                            // Drawn as a line of words; the tap area is the full 44.
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -NudgeSpace.s)
                }
            }
        }
    }

    /// The friend's face and name, or Just me, with "Change ›" (frame: the For row).
    private var whoRow: some View {
        HStack(spacing: NudgeSpace.m) {
            switch who {
            case .friend(let person):
                PersonPhoto(name: person.name, photo: person.photo, size: 30)
                Text(person.calledBy).font(NudgeFont.textStrong)
            case .justMe:
                Image(systemName: "person").font(NudgeFont.textStrong).frame(width: 30).accessibilityHidden(true)
                Text("Just me").font(NudgeFont.textStrong)
            }
            Spacer(minLength: NudgeSpace.s)
            Text("Change").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
            Image(systemName: "chevron.right").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityHidden(true)
        }
        .foregroundStyle(NudgeColor.ink)
        .padding(.horizontal, NudgeSpace.l).frame(minHeight: 54)
        .fieldBox()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Change who it's for")
    }
}

extension ReminderFields where What == Text, Details == Text {
    /// The words drawn as they are, for the snapshot tests, which can't draw a text field.
    init(
        what: String, details: String, pings: [String], happens: String?, who: ReminderFor
    ) {
        self.init(
            pings: pings, happens: happens, who: who, changePing: { _ in }, addPing: {}, changeHappens: {},
            changeWho: {},
            what: what.isEmpty ? Text("What to remember?").foregroundStyle(NudgeColor.quiet) : Text(what),
            details: details.isEmpty ? Text("Optional").foregroundStyle(NudgeColor.quiet) : Text(details))
    }
}

/// The time chip's page (Tim, 2026-12-21): one pill per ping, the one being changed lit, then "+ Add another time".
/// With one ping, only "+ Add another time".
public struct ReminderTimeChoices: View {
    let times: [String]
    let lit: Int
    let pick: (Int) -> Void
    let add: () -> Void

    /// - Parameters:
    ///   - times: each ping in words ("Fri · 9 AM"), soonest first.
    ///   - lit: the ping the day and time pickers change.
    public init(times: [String], lit: Int, pick: @escaping (Int) -> Void, add: @escaping () -> Void) {
        self.times = times
        self.lit = lit
        self.pick = pick
        self.add = add
    }

    public var body: some View {
        FlowLine(spacing: NudgeSpace.s) {
            if times.count > 1 {
                ForEach(Array(times.enumerated()), id: \.offset) { index, time in
                    ChoicePill(time, selected: index == lit, size: .compact) { pick(index) }
                }
            }
            Button(action: add) {
                Text("+ Add another time").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A field with its label and, on the label's line, a quiet word on the right ("Change", "Optional"), as the reminder
/// card draws REMIND ME and WHEN IT HAPPENS.
private struct LabelledBox<Value: View>: View {
    let label: String
    let trailing: String?
    let action: (() -> Void)?
    let value: Value

    /// - Parameter action: what tapping `trailing` does; nil when the whole box is the button.
    init(_ label: String, trailing: String?, action: (() -> Void)? = nil, @ViewBuilder value: () -> Value) {
        self.label = label
        self.trailing = trailing
        self.action = action
        self.value = value()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack {
                Text(label).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Spacer(minLength: NudgeSpace.s)
                if let trailing, let action {
                    Text(trailing).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
                        // The tap area is the full 44 around the word, without moving the label's line.
                        .overlay {
                            Button(action: action) { Color.clear.frame(minWidth: 44, minHeight: 44) }
                                .buttonStyle(.plain).contentShape(Rectangle())
                                .accessibilityLabel("Change the time")
                        }
                } else if let trailing {
                    Text(trailing).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            value.font(NudgeFont.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSheetSpace.insideField)
        .fieldBox()
        .contentShape(Rectangle())
    }
}

/// The reminder card's footer: "A reminder pings you. No stars, no streak.", then Save reminder; under it Cancel, or in
/// the chat "Make it a promise instead", which swaps the card for the promise card (spec F11a, F9).
public struct ReminderCardButtons: View {
    /// Where the card is.
    public enum Place: Sendable {
        /// Made by hand: Cancel.
        case sheet
        /// In the chat: "Make it a promise instead".
        case chat
    }

    let place: Place
    let saving: Bool
    let canSave: Bool
    let save: () -> Void
    let other: () -> Void

    /// - Parameters:
    ///   - canSave: false while What is empty: Save reminder is off, the other button still works.
    ///   - other: Cancel, or Make it a promise instead.
    public init(
        place: Place, saving: Bool = false, canSave: Bool = true, save: @escaping () -> Void,
        other: @escaping () -> Void
    ) {
        self.place = place
        self.saving = saving
        self.canSave = canSave
        self.save = save
        self.other = other
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.s) {
            Label("A reminder pings you. No stars, no streak.", systemImage: "bell")
                .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                .multilineTextAlignment(.center)
            NudgeButton("Save reminder", systemImage: "bell", isLoading: saving, action: save).disabled(!canSave)
            NudgeButton(place == .sheet ? "Cancel" : "Make it a promise instead", kind: .quiet, action: other)
        }
    }
}

/// Every state of the card, for previews, the gallery and the snapshot tests: for a friend with WHEN IT HAPPENS set,
/// two pings, Just me on a blank card, No day yet, and the chat's footer. (Saving's spinner is in the preview: the
/// snapshot can't draw it.)
public struct ReminderCardStates: View {
    /// Which states: all of them, or one part, so each snapshot picture stays small.
    public enum Part: CaseIterable, Sendable {
        case all
        /// For a friend, with WHEN IT HAPPENS, and the sheet's footer.
        case friend
        /// Two pings, and the time page's choices.
        case twoPings
        /// Just me on a blank card, No day yet, and the chat's footer.
        case justMe
    }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.toButtons) {
            if part == .all || part == .friend {
                card(
                    .friend(.noah), what: "See Noah before he leaves",
                    details: "He leaves for Indonesia around Mar 28.", pings: ["Sat, Mar 21 · 9 AM"],
                    happens: "Sat, Mar 28")
                ReminderCardButtons(place: .sheet, save: {}, other: {})
            }
            if part == .all || part == .twoPings {
                card(
                    .friend(.sam), what: "Send Sam the photos", details: "",
                    pings: ["Fri, Dec 18 · 9 AM", "Sun · 9 AM"], happens: nil)
                ReminderTimeChoices(times: ["Fri · 9 AM", "Sun · 9 AM"], lit: 1, pick: { _ in }, add: {})
            }
            if part == .all || part == .justMe {
                card(.justMe, what: "", details: "", pings: ["Thu · 9 AM"], happens: nil)
                card(.justMe, what: "Find a new dentist", details: "", pings: [], happens: nil)
                ReminderCardButtons(place: .chat, save: {}, other: {})
            }
        }
    }

    private func card(_ who: ReminderFor, what: String, details: String, pings: [String], happens: String?)
        -> some View
    {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.eyebrowToTitle) {
            Text(who.eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            ReminderFields(what: what, details: details, pings: pings, happens: happens, who: who)
        }
    }
}

#Preview("Reminder card") {
    ScrollView { ReminderCardStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Reminder card, dark") {
    ScrollView { ReminderCardStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}

#Preview("Reminder card, saving") {
    ReminderCardButtons(place: .chat, saving: true, save: {}, other: {}).padding(NudgeSheetSpace.side)
        .background(NudgeColor.background)
}

#Preview("Reminder card, largest text") {
    ScrollView { ReminderCardStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .dynamicTypeSize(.accessibility3)
}

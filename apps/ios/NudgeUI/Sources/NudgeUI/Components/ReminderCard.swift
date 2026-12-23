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

/// The reminder card's fields (spec F11a; board "Exploring · quick reminders", approved by Tim on 2026-12-21): under
/// the card's title, which holds its words as a promise card's does (Tim, 2026-12-22), one line of chips, the time (every ping, "+ Add another time" and No day yet are on its page) and who it's for.
/// Details and When it happens wait behind "+ Details" and "+ When it happens" until used (shown from the start when
/// they have something). The card keeps one height from the start, with room for Details, so nothing jumps when it
/// opens. Repeats comes with regular promises (spec 016), on the time chip's page. Made by hand it sits in a
/// `NudgeSheet`, its words the sheet's `editableTitle` (`titleLimit: .reminder`), with `ReminderCardButtons` as its
/// footer. The chips are drawn only: each tap goes to its closure, and
/// the screen opens the picker.
public struct ReminderFields<Details: View>: View {
    let details: Details
    let time: String
    let happens: String?
    let who: ReminderFor
    let showsDetails: Bool
    let changeTime: () -> Void
    let changeHappens: () -> Void
    let changeWho: () -> Void
    let addDetails: () -> Void

    init(
        time: String, happens: String?, who: ReminderFor, showsDetails: Bool, changeTime: @escaping () -> Void,
        changeHappens: @escaping () -> Void, changeWho: @escaping () -> Void, addDetails: @escaping () -> Void,
        details: Details
    ) {
        self.details = details
        self.time = time
        self.happens = happens
        self.who = who
        self.showsDetails = showsDetails
        self.changeTime = changeTime
        self.changeHappens = changeHappens
        self.changeWho = changeWho
        self.addDetails = addDetails
    }

    public var body: some View {
        // Underneath, hidden: the card with Details open, which sets the height from the start (Tim, 2026-12-21).
        ZStack(alignment: .top) {
            fields(details: Text(" \n "), showsDetails: true, happens: nil)
                .hidden().accessibilityHidden(true)
            fields(details: details, showsDetails: showsDetails, happens: happens)
        }
    }

    private func fields(details: some View, showsDetails: Bool, happens: String?) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            FlowLine(spacing: NudgeSpace.s) {
                CardChip(time, hint: "Change when it reminds you", action: changeTime) {
                    Image(systemName: "calendar").foregroundStyle(NudgeColor.inkSoft)
                }
                .accessibilityLabel("Remind me").accessibilityValue(time)
                whoChip
            }
            if showsDetails { NudgeField("Details") { details } }
            if let happens {
                Button(action: changeHappens) {
                    LabelledBox("When it happens", trailing: "Change") { Text(happens).foregroundStyle(NudgeColor.ink) }
                }
                .buttonStyle(.plain)
                .accessibilityHint("The day it happens. It doesn't send a ping.")
            }
            if !showsDetails || happens == nil {
                HStack(spacing: NudgeSpace.xl) {
                    if !showsDetails { more("+ Details", action: addDetails) }
                    if happens == nil {
                        more("+ When it happens", action: changeHappens)
                            .accessibilityHint("Optional. The day it happens. It doesn't send a ping.")
                    }
                }
                .padding(.horizontal, NudgeSheetSpace.insideField)
            }
        }
        // The full width, chips from the left, as What's box made it before the words moved to the title.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The friend's face and name, or Just me.
    private var whoChip: some View {
        CardChip(who.name, hint: "Change who it's for", action: changeWho) {
            switch who {
            case .friend(let person): PersonPhoto(name: person.name, photo: person.photo, size: 24)
            case .justMe: Image(systemName: "person").foregroundStyle(NudgeColor.inkSoft)
            }
        }
    }

    /// A quiet "+ Details" link: drawn as words, the tap area the full 44.
    private func more(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -NudgeSpace.s)
    }
}

extension ReminderFor {
    /// The who chip's words: the name as saved, or Just me.
    var name: String {
        switch self {
        case .friend(let person): person.calledBy
        case .justMe: "Just me"
        }
    }
}

/// A chip on the reminder card: white, an icon or face then bold words (board "Exploring · quick reminders").
private struct CardChip<Lead: View>: View {
    let words: String
    let hint: String
    let action: () -> Void
    let lead: Lead

    init(_ words: String, hint: String, action: @escaping () -> Void, @ViewBuilder lead: () -> Lead) {
        self.words = words
        self.hint = hint
        self.action = action
        self.lead = lead()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                lead.font(NudgeFont.body(13, .semibold, relativeTo: .subheadline)).accessibilityHidden(true)
                Text(words).font(NudgeFont.body(13.5, .bold, relativeTo: .subheadline))
                    .foregroundStyle(NudgeColor.ink)
            }
            .padding(.leading, NudgeSpace.s).padding(.trailing, NudgeSpace.m).frame(minHeight: 34)
            .background(NudgeColor.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(NudgeColor.line))
            // Drawn 34 pt; the tap area is the full 44.
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -5)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint)
    }
}

extension ReminderFields where Details == Text {
    /// The details drawn as they are, for the snapshot tests, which can't draw a text field.
    init(details: String, time: String, happens: String?, who: ReminderFor, showsDetails: Bool) {
        self.init(
            time: time, happens: happens, who: who, showsDetails: showsDetails, changeTime: {}, changeHappens: {},
            changeWho: {}, addDetails: {}, details: Text(details))
    }
}

/// What the reminder card's title says while it's empty: short, so it fits on one line in the title's big type, as
/// "What will you do?" does on a promise (the field's prompt doesn't wrap).
public let reminderWhatPrompt = "What to remember?"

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

/// Every state of the card, for previews, the gallery and the snapshot tests (board "Exploring · quick reminders"):
/// for a friend with Details and When it happens open, two pings with the time page's choices, a blank card for Just
/// me, No day yet, and the chat's footer. (Saving's spinner is in the preview: the snapshot can't draw it.)
public struct ReminderCardStates: View {
    /// Which states: all of them, or one part, so each snapshot picture stays small.
    public enum Part: CaseIterable, Sendable {
        case all
        /// For a friend, with Details and When it happens, and the sheet's footer.
        case friend
        /// Two pings, and the time page's choices.
        case twoPings
        /// The ping tray's choices.
        case howEarly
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
                    details: "He leaves for Indonesia around Mar 28.",
                    time: "Sat, Mar 21 · 9 AM", happens: "Sat, Mar 28")
                ReminderCardButtons(place: .sheet, save: {}, other: {})
            }
            if part == .all || part == .twoPings {
                card(.friend(.sam), what: "Send Sam the photos", details: "", time: "Fri · 9 AM +1", happens: nil)
                ReminderTimeChoices(times: ["Fri · 9 AM", "Sun · 9 AM"], lit: 1, pick: { _ in }, add: {})
            }
            if part == .all || part == .howEarly {
                ReminderPingChoices(from: "Sun, Mar 28", picked: .dayBefore, pick: { _ in })
            }
            if part == .all || part == .justMe {
                card(.justMe, what: "", details: "", time: "10:41 AM", happens: nil)
                ReminderCardButtons(place: .sheet, canSave: false, save: {}, other: {})
                card(.justMe, what: "Find a new dentist", details: "", time: "No day yet", happens: nil)
                ReminderCardButtons(place: .chat, save: {}, other: {})
            }
        }
    }

    /// As `NudgeSheet` lays it out: the eyebrow, the words as the title with its pencil (as when the keyboard is
    /// away: the snapshot can't draw the field), then the fields.
    private func card(_ who: ReminderFor, what: String, details: String, time: String, happens: String?)
        -> some View
    {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            VStack(alignment: .leading, spacing: NudgeSheetSpace.eyebrowToTitle) {
                Text(who.eyebrow).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                TitleWithButtons(what, prompt: reminderWhatPrompt, edit: {}) { PencilButton {} }
            }
            ReminderFields(details: details, time: time, happens: happens, who: who, showsDetails: !details.isEmpty)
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

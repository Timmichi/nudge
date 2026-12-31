import SwiftUI

/// The reminder card's fields (spec F11a; design A, board "Exploring · when a reminder pings", approved by Tim on
/// 2026-12-22): under the card's title, which holds its words as a promise card's does, the friend its words name
/// beside "+ Details", then one card with the day and its pings. A name in the words brings its
/// face, and × takes it off (Tim, 2026-12-22; board "One job each"). With `pickWho` you can pick a friend too (Tim,
/// 2026-12-31; `specs/012-reminders/spec.md`, "Who a reminder is about"): "About Priya", "Sam?" for a name two friends
/// share, or the empty tag spot a note line has. Each ping is a sentence counted from the day
/// ("Pings you the day before", its date and time under it); with none, "No ping" and "+ Add a ping"; with No day yet,
/// the day row alone. Repeats is the last row, when the screen gives it (`specs/016-repeats/spec.md`, rule 1). Details
/// waits behind "+ Details" until used (shown from the start when it has something). The card keeps one height from the
/// start, with room for Details, so nothing jumps when it opens. Made by hand it sits in a `NudgeSheet`, its words the
/// sheet's `editableTitle` (`titleLimit: .reminder`), with `ReminderCardButtons` as its footer. The rows are drawn only:
/// each tap goes to its closure, and the screen opens the picker tray.
public struct ReminderFields<Details: View>: View {
    let details: Details
    let day: String?
    let pings: [ReminderPingLine]
    let lit: Int?
    let who: Bubble.Person?
    let unsure: String?
    let showsDetails: Bool
    let repeats: RepeatsLine?
    let changeRepeats: () -> Void
    /// nil for a date that isn't made yet: the day row is only words, as on the promise card.
    let changeDay: (() -> Void)?
    let changePing: (Int) -> Void
    let addPing: () -> Void
    /// nil until the screen can pick a friend: then the card has no "About", no "Sam?" and no empty spot.
    let pickWho: (() -> Void)?
    let removeWho: () -> Void
    let addDetails: () -> Void

    init(
        day: String?, pings: [ReminderPingLine], lit: Int?, who: Bubble.Person?, unsure: String? = nil,
        showsDetails: Bool, repeats: RepeatsLine? = nil, changeRepeats: @escaping () -> Void = {},
        changeDay: (() -> Void)?, changePing: @escaping (Int) -> Void, addPing: @escaping () -> Void,
        pickWho: (() -> Void)? = nil, removeWho: @escaping () -> Void, addDetails: @escaping () -> Void,
        details: Details
    ) {
        self.details = details
        self.day = day
        self.pings = pings
        self.lit = lit
        self.who = who
        self.unsure = unsure
        self.showsDetails = showsDetails
        self.repeats = repeats
        self.changeRepeats = changeRepeats
        self.changeDay = changeDay
        self.changePing = changePing
        self.addPing = addPing
        self.pickWho = pickWho
        self.removeWho = removeWho
        self.addDetails = addDetails
    }

    public var body: some View {
        // Underneath, hidden: the card with Details open, which sets the height from the start (Tim, 2026-12-21).
        ZStack(alignment: .top) {
            fields(details: Text(" \n "), showsDetails: true, who: Bubble.Person(name: " "))
                .hidden().accessibilityHidden(true)
            fields(details: details, showsDetails: showsDetails, who: who)
        }
    }

    /// What was on the friend's line is gone before what takes its place shows.
    private static var swap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.15).delay(0.1)),
            removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    private func fields(details: some View, showsDetails: Bool, who: Bubble.Person?) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            if who != nil || pickWho != nil || !showsDetails {
                HStack(spacing: NudgeSpace.l) {
                    if let who {
                        FriendChip(person: who, pick: pickWho, remove: removeWho).layoutPriority(1)
                            .transition(Self.swap)
                    } else if let pickWho {
                        nobodyYet(pickWho).id(unsure).transition(Self.swap)
                    }
                    // The chip gets the rest of the row, so only a very long name is cut.
                    if !showsDetails {
                        // Another one with a face, with "Sam?" and with neither, so it never slides across the name.
                        more("+ Details", action: addDetails).fixedSize().id(who == nil ? unsure ?? "" : nil)
                            .transition(Self.swap)
                    }
                }
                // As tall with nobody named, so the day under it doesn't move when a face appears.
                .frame(minHeight: 34)
            }
            if showsDetails { NudgeField("Details") { details } }
            FieldGroup {
                if let changeDay {
                    Button(action: changeDay) { dayRow(.link("Change")) }.buttonStyle(.plain)
                        .accessibilityHint("Change the day")
                } else {
                    dayRow(.none)
                }
                if day != nil {
                    ReminderPingRows(pings: pings, lit: lit, change: changePing, add: addPing)
                    if let repeats {
                        Button(action: changeRepeats) { RepeatsRow(repeats) }.buttonStyle(.plain)
                    }
                }
            }
        }
        // The full width, the chip from the left.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Sam?" for a name two friends share, or the empty spot: a tap picks who it's about. Drawn small, the tap area
    /// the full 44.
    private func nobodyYet(_ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Group {
                if let unsure { DottedTag("\(unsure)?") } else { TagSpot() }
            }
            .padding(9).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(-9)
        .accessibilityLabel(unsure.map { "\($0)? Which \($0)? Pick one." } ?? "Add who it's about")
    }

    private func dayRow(_ trailing: FieldRow.Trailing) -> some View {
        FieldRow(systemImage: "calendar", value: day ?? "No day yet", trailing: trailing, empty: day == nil)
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

/// The friend a reminder is about, on its card: their face and name in a white capsule, and × to take them off. With
/// `pick` it says "About Priya", and a tap on the name picks someone else; without, only × is a button.
private struct FriendChip: View {
    let person: Bubble.Person
    let pick: (() -> Void)?
    let remove: () -> Void

    var body: some View {
        Group {
            if let pick {
                Button(action: pick) { label }.buttonStyle(.plain)
                    .accessibilityLabel("About \(person.calledBy)").accessibilityHint("Change who it's about")
            } else {
                label
            }
        }
        .overlay(alignment: .trailing) {
            Button(action: remove) {
                Image(systemName: "xmark").font(NudgeFont.body(11, .bold, relativeTo: .subheadline))
                    .foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(person.calledBy)")
        }
        .background(NudgeColor.paper, in: Capsule())
        .overlay(Capsule().strokeBorder(NudgeColor.line))
        // × with the keyboard up: the words are still being typed.
        .keepsKeyboard()
    }

    private var label: some View {
        HStack(spacing: 6) {
            PersonPhoto(name: person.name, photo: person.photo, size: 24).accessibilityHidden(true)
            HStack(spacing: 4) {
                if pick != nil {
                    // Never cut: a long name gives way.
                    Text("About").font(NudgeFont.body(13.5, .medium, relativeTo: .subheadline))
                        .foregroundStyle(NudgeColor.inkSoft).fixedSize()
                }
                Text(person.calledBy).font(NudgeFont.body(13.5, .bold, relativeTo: .subheadline)).lineLimit(1)
                    .foregroundStyle(NudgeColor.ink)
            }
        }
        // Room for the ×, which is drawn small with the full 44 to tap.
        .padding(.leading, NudgeSpace.s).padding(.trailing, 38).frame(minHeight: 34)
        .contentShape(Capsule())
    }
}

extension ReminderFields where Details == Text {
    /// The details drawn as they are, for the snapshot tests, which can't draw a text field.
    init(
        details: String, day: String?, pings: [ReminderPingLine], lit: Int? = nil, who: Bubble.Person?,
        unsure: String? = nil, picksWho: Bool = false, repeats: RepeatsLine? = nil, dayStays: Bool = false
    ) {
        self.init(
            day: day, pings: pings, lit: lit, who: who, unsure: unsure, showsDetails: !details.isEmpty,
            repeats: repeats, changeDay: dayStays ? nil : {}, changePing: { _ in }, addPing: {},
            pickWho: picksWho ? {} : nil, removeWho: {}, addDetails: {}, details: Text(details))
    }
}

/// What the reminder card's title says while it's empty: short, so it fits on one line in the title's big type, as
/// "What will you do?" does on a promise (the field's prompt doesn't wrap).
public let reminderWhatPrompt = "What to remember?"

/// The reminder card's footer: "No stars on its own.", then Save reminder; under it Cancel, or in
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
            Label("No stars on its own.", systemImage: "bell")
                .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                .multilineTextAlignment(.center)
            NudgeButton("Save reminder", systemImage: "bell", isLoading: saving, action: save).disabled(!canSave)
            NudgeButton(place == .sheet ? "Cancel" : "Make it a promise instead", kind: .quiet, action: other)
        }
    }
}

/// Every state of the card, for previews, the gallery and the snapshot tests (board "Exploring · when a reminder
/// pings", A1 to A4): for a friend with Details and its ping that day, two pings with one being changed and the ping
/// tray's choices, a blank card with no ping, No day yet, and the chat's footer. (Saving's spinner is in the
/// preview: the snapshot can't draw it.)
public struct ReminderCardStates: View {
    /// Which states: all of them, or one part, so each snapshot picture stays small.
    public enum Part: CaseIterable, Sendable {
        case all
        /// For a friend, with Details and one ping that day, and the sheet's footer.
        case friend
        /// Two pings, the second being changed.
        case twoPings
        /// The ping tray's choices, for the second.
        case howEarly
        /// Nobody on a blank card with no ping, No day yet, and the chat's footer.
        case nobody
        /// A repeat's next date, not made yet: its day can't be changed.
        case dayStays
        /// Picking who it's about: a friend the words name, one picked by hand with a long name, "Sam?", and the empty
        /// spot, without Details and with.
        case about
    }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.toButtons) {
            if part == .all || part == .friend {
                card(
                    .sam, what: "Pick up Sam's jersey", details: "The shop on Elm St, open until 6 PM.",
                    day: "For Thu, Dec 24", pings: [ReminderPingLine(sentence: "Pings you that day at 9 AM")])
                ReminderCardButtons(place: .sheet, save: {}, other: {})
            }
            if part == .all || part == .twoPings {
                card(
                    .noah, what: "Noah leaves for Indonesia", details: "", day: "For Sun, Mar 28",
                    pings: [
                        ReminderPingLine(sentence: "Pings you a week before", when: "Sun, Mar 21 at 9 AM"),
                        ReminderPingLine(sentence: "Pings you the day before", when: "Sat, Mar 27 at 6 PM"),
                    ], lit: 1)
            }
            if part == .all || part == .howEarly {
                ReminderPingChoices(from: "Sun, Mar 28", picked: .dayBefore, pick: { _ in })
            }
            if part == .all || part == .nobody {
                card(nil, what: "", details: "", day: "For today, Tue Dec 22", pings: [])
                ReminderCardButtons(place: .sheet, canSave: false, save: {}, other: {})
                card(nil, what: "Find a new dentist", details: "", day: nil, pings: [])
                ReminderCardButtons(place: .chat, save: {}, other: {})
            }
            if part == .all || part == .dayStays {
                ReminderFields(
                    details: "", day: "For Tue, Jan 5",
                    pings: [ReminderPingLine(sentence: "Pings you the day before", when: "Mon, Jan 4 at 9 AM")],
                    who: .noah, repeats: RepeatsLine(value: "Every 2 weeks on Tue"), dayStays: true)
            }
            if part == .all || part == .about {
                about("Get Sam a gift", who: .sam)
                about("Order the cake", who: Bubble.Person(name: "Grandma Rosalind Featherstonehaugh"))
                about("Call Sam", unsure: "Sam")
                about("Sign up for the hot cocoa run")
                about("Sign up for the hot cocoa run", details: "Sign up by 1/20.")
            }
        }
    }

    /// The words, and the card's fields with no day: only who it's about changes.
    private func about(
        _ what: String, who: Bubble.Person? = nil, unsure: String? = nil, details: String = ""
    ) -> some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            TitleWithButtons(what, prompt: reminderWhatPrompt, edit: {}) { PencilButton {} }
            ReminderFields(details: details, day: nil, pings: [], who: who, unsure: unsure, picksWho: true)
        }
    }

    /// As `NudgeSheet` lays it out: the eyebrow, the words as the title with its pencil (as when the keyboard is
    /// away: the snapshot can't draw the field), then the fields.
    private func card(
        _ who: Bubble.Person?, what: String, details: String, day: String?, pings: [ReminderPingLine], lit: Int? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: NudgeSheetSpace.between) {
            VStack(alignment: .leading, spacing: NudgeSheetSpace.eyebrowToTitle) {
                Text("New reminder").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                TitleWithButtons(what, prompt: reminderWhatPrompt, edit: {}) { PencilButton {} }
            }
            ReminderFields(details: details, day: day, pings: pings, lit: lit, who: who)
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

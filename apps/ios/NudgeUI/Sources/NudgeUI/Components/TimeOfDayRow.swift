import SwiftUI

/// The three parts of a day a promise can be for.
public enum DayPart: String, CaseIterable, Codable, Sendable {
    case morning, afternoon, evening

    /// "Morning", as its pill says it.
    public var title: String { rawValue.capitalized }
}

/// The line under Time of day: when it reminds you, or that it doesn't. The screen gives the words.
public struct ReminderLine: Equatable, Sendable {
    /// "Reminds you at 5 PM", or "No reminder".
    public let words: String
    /// It reminds you: a bell, else a bell crossed out.
    public let isOn: Bool
    /// "Change" shows. Not with nothing picked and no reminder: there's nothing to change yet.
    public let canChange: Bool
    /// The longest words any of the choices would give. The line keeps their height, so nothing moves on a tap.
    public let longest: String?

    public init(_ words: String, isOn: Bool, canChange: Bool = true, longest: String? = nil) {
        self.words = words
        self.isOn = isOn
        self.canChange = canChange
        self.longest = longest
    }
}

/// A promise's one question about time, "Time of day" (`specs/012-reminders/spec.md`, point 7; Tim, 2026-12-26):
/// Morning, Afternoon, Evening or Pick a time, and under them when it reminds you. A row of the card's `FieldGroup`,
/// under its day. It keeps one height whatever is picked.
public struct TimeOfDayRow: View {
    public enum Picked: Equatable, Sendable {
        case part(DayPart)
        /// An exact time, as the pill says it ("7 PM").
        case time(String)
    }

    let picked: Picked?
    let passed: Set<DayPart>
    let reminder: ReminderLine
    let notificationsOff: Bool
    let hidesQuestion: Bool
    let guessed: Bool
    let locked: Bool
    let pick: (DayPart) -> Void
    let pickTime: () -> Void
    let change: (() -> Void)?
    let turnOn: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var clockWidth: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var bellWidth: CGFloat = 16

    /// - Parameters:
    ///   - passed: the parts of today that are over, which can't be picked.
    ///   - notificationsOff: iOS won't show Nudge's notifications.
    ///   - hidesQuestion: its first line keeps its place but isn't drawn: a field to type the time in covers it.
    ///   - guessed: the exact time is Nudge's guess: "7 PM?".
    ///   - locked: on a saved chat card: it reads as words, and nothing can be tapped.
    ///   - pick: a part was tapped, the picked one too: the screen clears that one.
    ///   - pickTime: "Pick a time", or the exact time already picked, was tapped.
    ///   - change: "Change" was tapped, to move the reminder or turn it off. None on a chat card, which has no "Change".
    ///   - turnOn: "Turn on" was tapped: open iOS Settings.
    public init(
        picked: Picked?, passed: Set<DayPart> = [], reminder: ReminderLine, notificationsOff: Bool = false,
        hidesQuestion: Bool = false, guessed: Bool = false, locked: Bool = false,
        pick: @escaping (DayPart) -> Void, pickTime: @escaping () -> Void, change: (() -> Void)?,
        turnOn: @escaping () -> Void = {}
    ) {
        self.picked = picked
        self.passed = passed
        self.reminder = reminder
        self.notificationsOff = notificationsOff
        self.hidesQuestion = hidesQuestion
        self.guessed = guessed
        self.locked = locked
        self.pick = pick
        self.pickTime = pickTime
        self.change = change
        self.turnOn = turnOn
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            question.opacity(hidesQuestion ? 0 : 1).accessibilityHidden(hidesQuestion)
            choices
            line
            // Its room is kept while there's no reminder, so a tap on a choice moves nothing.
            if notificationsOff {
                NotificationsOffLine(turnOn: turnOn).padding(.bottom, NudgeSpace.s)
                    .opacity(reminder.isOn ? 1 : 0).disabled(!reminder.isOn)
                    .accessibilityHidden(!reminder.isOn)
            }
        }
        .padding(.horizontal, NudgeSpace.l)
        .fieldBox()
        .allowsHitTesting(!locked).accessibilityHidden(locked)
        .overlay {
            if locked {
                Color.clear.accessibilityElement().accessibilityLabel("Time of day, \(pickedWords). \(reminder.words)")
            }
        }
    }

    private var pickedWords: String {
        switch picked {
        case .part(let part): part.title
        case .time(let time): time
        case nil: "none"
        }
    }

    private var question: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "clock").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                .frame(width: clockWidth).accessibilityHidden(true)
            let title = Text("Time of day").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
            let optional = Text("Optional").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .opacity(locked ? 0 : 1)
            // At large text it goes under, as the other rows' links do, so neither breaks in the middle of a word.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NudgeSpace.s) {
                    title
                    Spacer(minLength: 0)
                    optional
                }
                VStack(alignment: .leading, spacing: 0) {
                    title
                    optional
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, NudgeSpace.s).frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    private var choices: some View {
        // Each pill is drawn 40 pt tall in a 44 pt tap area.
        VStack(spacing: NudgeSpace.s) {
            // Three words side by side don't fit at the accessibility sizes.
            let row =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: NudgeSpace.xs)) : AnyLayout(HStackLayout(spacing: NudgeSpace.s))
            row {
                ForEach(DayPart.allCases, id: \.self) { part in
                    let isPicked = picked == .part(part)
                    // One already picked can still be tapped off.
                    let isPassed = (locked || passed.contains(part)) && !isPicked
                    TimePill(part.title, picked: isPicked, passed: isPassed) { pick(part) }
                }
            }
            if case .time(let time) = picked {
                TimePill(guessed ? "\(time)?" : time, picked: true, action: pickTime)
                    .accessibilityLabel(guessed ? "\(time), Nudge's guess" : time)
                    .accessibilityHint("Change or remove the time")
            } else {
                TimePill("Pick a time", picked: false, passed: locked, action: pickTime)
            }
        }
    }

    private var line: some View {
        Button(action: { change?() }) {
            ZStack(alignment: .leading) {
                if let longest = reminder.longest { lineWords(longest, isOn: true).hidden() }
                lineWords(reminder.words, isOn: reminder.isOn)
            }
            .padding(.vertical, NudgeSpace.m).frame(minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Read as words, with nothing to tap, until there's something to change. Not `disabled`, which would fade them.
        .allowsHitTesting(reminder.canChange)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reminder.words)
        .accessibilityHint(reminder.canChange ? "Change the reminder" : "")
        .accessibilityAddTraits(reminder.canChange ? .isButton : .isStaticText)
        .accessibilityRemoveTraits(reminder.canChange ? .isStaticText : .isButton)
        .accessibilityAction { if reminder.canChange { change?() } }
    }

    private func lineWords(_ words: String, isOn: Bool) -> some View {
        let row =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NudgeSpace.xs))
            : AnyLayout(HStackLayout(spacing: NudgeSpace.s))
        return row {
            HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                Image(systemName: isOn ? "bell" : "bell.slash").frame(width: bellWidth)
                // "9" and "AM" stay on one line.
                Text(words.replacing(" AM", with: "\u{00A0}AM").replacing(" PM", with: "\u{00A0}PM"))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if change != nil {
                HStack(spacing: NudgeSpace.s) {
                    Text("Change").fixedSize()
                    Image(systemName: "chevron.right").font(NudgeFont.caption)
                }
                // Its room is kept, so the words wrap alike with it and without.
                .opacity(reminder.canChange ? 1 : 0)
            }
        }
        .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
    }
}

/// One answer: grey, or a pink wash with a maroon edge once picked; pale when its part of today is over.
private struct TimePill: View {
    let title: String
    let picked: Bool
    let passed: Bool
    let action: () -> Void

    init(_ title: String, picked: Bool, passed: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.picked = picked
        self.passed = passed
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(NudgeFont.textStrong).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(picked ? NudgeColor.maroon : NudgeColor.ink)
                .padding(.horizontal, NudgeSpace.s)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(picked ? NudgeColor.choiceWash : NudgeColor.choice, in: Capsule())
                .overlay { if picked { Capsule().strokeBorder(NudgeColor.maroon, lineWidth: 1.5) } }
                .opacity(passed ? 0.4 : 1)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(passed)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityHint(passed ? "This part of today is over" : "")
    }
}

/// Every state, for previews, the gallery and the snapshot tests, each in the promise's card under its day: nothing
/// picked, Evening and an exact time (the drawing's three), then a part of today that's over, the reminder turned off,
/// iOS's notifications off, and two reminders, on two lines.
public struct TimeOfDayStates: View {
    /// Which ones, so each snapshot picture stays small.
    public enum Part: CaseIterable, Sendable { case drawn, passedAndOff, notificationsAndTwo }

    let parts: [Part]

    public init(_ parts: [Part] = Part.allCases) { self.parts = parts }

    static let two = "Reminds you Wed, Dec 30 at 9 AM, and at 5 PM on the day"

    public var body: some View {
        VStack(spacing: NudgeSheetSpace.between) {
            if parts.contains(.drawn) {
                card(nil, ReminderLine("No reminder", isOn: false, canChange: false))
                card(.part(.evening), ReminderLine("Reminds you at 5 PM", isOn: true))
                card(.time("7 PM"), ReminderLine("Reminds you at 6 PM", isOn: true))
            }
            if parts.contains(.passedAndOff) {
                card(
                    .part(.afternoon), day: "Today", passed: [.morning], ReminderLine("Reminds you at 1 PM", isOn: true)
                )
                card(.part(.evening), ReminderLine("No reminder", isOn: false))
            }
            if parts.contains(.notificationsAndTwo) {
                card(.part(.evening), ReminderLine("Reminds you at 5 PM", isOn: true), notificationsOff: true)
                card(.part(.evening), day: "Wed, Jan 6", ReminderLine(Self.two, isOn: true))
            }
        }
    }

    private func card(
        _ picked: TimeOfDayRow.Picked?, day: String = "Wed, Dec 30", passed: Set<DayPart> = [],
        _ reminder: ReminderLine, notificationsOff: Bool = false
    ) -> some View {
        FieldGroup {
            FieldRow(systemImage: "calendar", value: day, trailing: .link("Move"))
            TimeOfDayRow(
                picked: picked, passed: passed, reminder: reminder, notificationsOff: notificationsOff, pick: { _ in },
                pickTime: {}, change: {})
            RepeatsRow(RepeatsLine(value: "Never"))
        }
    }
}

#Preview("Time of day") {
    ScrollView { TimeOfDayStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Time of day, dark") {
    ScrollView { TimeOfDayStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}

#Preview("Time of day, largest text") {
    ScrollView { TimeOfDayStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Time of day, tap the choices") {
    @Previewable @State var picked: DayPart?
    let reminder =
        picked == nil
        ? ReminderLine("No reminder", isOn: false, canChange: false, longest: TimeOfDayStates.two)
        : ReminderLine(TimeOfDayStates.two, isOn: true, longest: TimeOfDayStates.two)
    FieldGroup {
        TimeOfDayRow(
            picked: picked.map { .part($0) }, reminder: reminder, pick: { picked = picked == $0 ? nil : $0 },
            pickTime: {}, change: {})
    }
    .padding(NudgeSheetSpace.side).background(NudgeColor.background)
}

import SwiftUI

/// A row on a promise's card that opens something (the final Sheet/new-promise and Sheet/details · promise; board
/// "Exploring · F4 promises", g option 3, picked 2026-12-07): an icon, what it is ("Tue, Dec 8", "Counts as · Meet up"),
/// and on the right either a "Change ›" link or "Locked on its day" with a lock. Drawn only: the screen wraps it in a
/// `Button` or a `Menu`, so one look serves both. The link is ink soft like every control (2026-12-07), not maroon.
/// In a `FieldGroup` it draws no box of its own (board "Exploring · one-tap promise and the promise sheet", 2026-12-15).
public struct FieldRow: View {
    public enum Trailing: Sendable, Equatable {
        /// A link that says what tapping does ("Change", "Move").
        case link(String)
        /// On its day: the day can't change. The value is ink soft, as it can't be tapped.
        case locked
        /// What it opens is open under it (the time wheel): "Done ⌃" closes it, and the row is tinted.
        case done
        case none
    }

    /// The value is Nudge's guess ("this weekend" read as Sat, Dec 26; spec 010, "A guessed day or time", board "Guessed
    /// day marker"): it sits in a white chip with a hairline and a "?", as the Notes date chip. `checking` while its tray
    /// is open: the chip turns maroon with the row.
    public enum Guess: Sendable { case none, guessed, checking }

    let systemImage: String
    let label: String?
    let value: String
    let trailing: Trailing
    let oneLine: Bool
    let empty: Bool
    let guess: Guess
    let labelStays: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - label: a quiet word before the value ("Counts as"); nil for none.
    ///   - value: what's set, in strong ink ("Tue, Dec 8", "Meet up").
    ///   - oneLine: a long value ends in "…" instead of wrapping, so the row keeps one height (a chat card's rows). At the
    ///     accessibility text sizes no row is cut, this one or any other: the value wraps, with the link under it when
    ///     both don't fit side by side.
    ///   - empty: nothing is set and `value` says what to add ("Add a time"): quiet ink, not strong.
    ///   - guess: the value is Nudge's guess, shown in its chip with a "?".
    ///   - labelStays: the label is never cut ("Repeats"): a long value beside it ends in "…" sooner.
    public init(
        systemImage: String, label: String? = nil, value: String, trailing: Trailing = .link("Change"),
        oneLine: Bool = false, empty: Bool = false, guess: Guess = .none, labelStays: Bool = false
    ) {
        self.systemImage = systemImage
        self.label = label
        self.value = value
        self.trailing = trailing
        self.oneLine = oneLine
        self.empty = empty
        self.guess = guess
        self.labelStays = labelStays
    }

    /// What the right side says, for VoiceOver too.
    private var trailingWords: String? {
        switch trailing {
        case .link(let words): words
        case .locked: "Locked on its day"
        case .done: "Done"
        case .none: nil
        }
    }

    private var trailingIcon: String {
        switch trailing {
        case .locked: "lock"
        case .done: "chevron.up"
        case .link, .none: "chevron.right"
        }
    }

    public var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    sideBySide
                    stacked
                }
            } else {
                sideBySide
            }
        }
        .padding(.horizontal, NudgeSpace.l)
        // Room above and below a value on two lines; one line still sits in the 50 pt row.
        .padding(.vertical, NudgeSpace.s)
        .frame(minHeight: 50)
        .background {
            if trailing == .done { Rectangle().fill(NudgeColor.openRow) }
        }
        .fieldBox()
        .contentShape(Rectangle())
        // VoiceOver: "Counts as Meet up", then what tapping does ("Change"), or that it's locked.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [label, value].compactMap(\.self).joined(separator: " ") + (guess == .none ? "" : ", Nudge's guess")
        )
        .accessibilityValue(trailing == .locked ? "Locked on its day" : "")
        .accessibilityHint(trailing == .locked ? "" : trailingWords ?? "")
    }

    private var sideBySide: some View {
        HStack(spacing: NudgeSpace.s) {
            icon
            if let label { labelWords(label).lineLimit(1).layoutPriority(labelStays ? 2 : 0) }
            // The link on the right is never cut short ("Fixe…", Tim 2026-12-14): it keeps its own width, and a long
            // value wraps onto a second line instead. The quiet label before the value gives way first, unless it stays.
            if guess == .none {
                valueWords.lineLimit(oneLine ? 1 : nil)
                    .fixedSize(horizontal: false, vertical: !oneLine).layoutPriority(1)
            } else {
                guessChip.lineLimit(1).layoutPriority(1)
            }
            Spacer(minLength: 0)
            link
        }
    }

    /// The largest text leaves no room beside the link: the label, the value and the link one under the other.
    private var stacked: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
            icon
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                if let label { labelWords(label) }
                if guess == .none { valueWords } else { guessChip }
                HStack(spacing: NudgeSpace.s) { link }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var icon: some View {
        Image(systemName: systemImage).font(NudgeFont.textStrong).foregroundStyle(valueInk)
            // In a chat card it stops growing at its column's width: past that it ran into the words.
            .dynamicTypeSize(...(oneLine ? DynamicTypeSize.xxxLarge : .accessibility5))
            .frame(width: 22).accessibilityHidden(true)
    }

    private func labelWords(_ label: String) -> some View {
        Text(label).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
    }

    private var valueWords: some View {
        Text(value).font(empty ? NudgeFont.text : NudgeFont.textStrong).foregroundStyle(valueInk)
    }

    @ViewBuilder private var link: some View {
        if let trailingWords {
            Text(trailingWords).font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft).fixedSize()
            Image(systemName: trailingIcon).font(NudgeFont.caption)
                .foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
        }
    }

    private var valueInk: Color { trailing == .locked || empty ? NudgeColor.inkSoft : NudgeColor.ink }

    /// The guess in its chip, "Sat, Dec 26?".
    private var guessChip: some View {
        let checking = guess == .checking
        return Text("\(value)?").font(NudgeFont.textStrong)
            .foregroundStyle(checking ? NudgeColor.maroon : NudgeColor.ink)
            .padding(.horizontal, NudgeSpace.s).frame(minHeight: 30)
            // While its tray is open the row's pink shows through, as on the board.
            .background(Capsule().fill(checking ? Color.clear : NudgeColor.paper))
            .overlay(Capsule().strokeBorder(checking ? NudgeColor.maroon : NudgeColor.chipEdge, lineWidth: 1))
    }
}

extension View {
    /// A field's own white box with its edge, unless it's in a `FieldGroup`, whose card is the box.
    func fieldBox() -> some View { modifier(FieldBox()) }
}

private struct FieldBox: ViewModifier {
    @Environment(\.inFieldGroup) private var grouped

    func body(content: Content) -> some View {
        // Only the group's own rows go without a box: a field inside a row's value has its own again.
        let inner = content.environment(\.inFieldGroup, false)
        if grouped {
            inner
        } else {
            let box = RoundedRectangle(cornerRadius: NudgeRadius.field)
            // Clipped, so an open row's wash keeps to the rounded corners.
            inner.clipShape(box).background(NudgeColor.paper, in: box).overlay(box.strokeBorder(NudgeColor.line))
        }
    }
}

/// One plan already on a day: who it's with, then what and when ("Sam · Holiday party · 8 PM").
/// Used under the day picker and in "Already on Tue".
public struct PlanLine: View {
    let people: [Bubble.Person]
    let title: String

    /// - Parameter title: what and when, as the screen words it ("Go for a run · 7 AM").
    public init(people: [Bubble.Person], title: String) {
        self.people = people
        self.title = title
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            PersonChip(people).fixedSize()
            Text(title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "You already have it on that day" (board "Exploring · F4 promises", b, option C, picked 2026-12-07): when What
/// matches a promise already on the day picked, the card shows that one in a dashed maroon box, with "Add Sam to it?"
/// and "Open it". Without friends on the new card only "Open it" shows. The board fills "Add Sam to it?" in maroon; it's
/// outlined so the card keeps one main button.
public struct AlreadyOnDay: View {
    let day: String
    let plan: PlanLine
    let addTitle: String?
    let add: () -> Void
    let open: () -> Void

    /// - Parameters:
    ///   - day: the short day name ("Tue").
    ///   - addTitle: "Add Sam to it?", or nil when there's nobody to add.
    public init(
        day: String, plan: PlanLine, addTitle: String?, add: @escaping () -> Void, open: @escaping () -> Void
    ) {
        self.day = day
        self.plan = plan
        self.addTitle = addTitle
        self.add = add
        self.open = open
    }

    /// Outlined, not filled: the card's one main button stays "Promise it" (maroon only for one main button,
    /// 2026-12-07).
    /// - Parameter wrap: one under the other, a long label wraps inside the card instead of running past it.
    @ViewBuilder private func buttons(wrap: Bool) -> some View {
        if let addTitle {
            NudgeButton(addTitle, kind: .outlined, action: add).fixedSize(horizontal: !wrap, vertical: true)
        }
        NudgeButton("Open it", kind: .quiet, action: open).fixedSize()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("Already on \(day)").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            plan
            // Side by side when they fit; one under the other with large text or a long "Add Priya & Sam to it?".
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NudgeSpace.s) { buttons(wrap: false) }
                VStack(alignment: .leading, spacing: NudgeSpace.s) { buttons(wrap: true) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSpace.m)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(
            RoundedRectangle(cornerRadius: NudgeRadius.field)
                .strokeBorder(NudgeColor.maroon.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
    }
}

/// A friend in the friend list (Tim, 2026-12-23; board "Exploring · everyone on a promise", phone 4): their photo, full
/// name and a round tick. Rows go in a `FieldGroup`, which draws the card and the lines between them. A friend whose tick
/// can't change is faded.
public struct FriendPickRow: View {
    let person: Bubble.Person
    let picked: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    public init(_ person: Bubble.Person, picked: Bool, action: @escaping () -> Void) {
        self.person = person
        self.picked = picked
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                PersonPhoto(name: person.name, photo: person.photo, size: 42)
                Text(person.name).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink).lineLimit(1)
                Spacer(minLength: NudgeSpace.s)
                mark.accessibilityHidden(true)
            }
            .padding(.horizontal, NudgeSpace.l).frame(minHeight: 64)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    @ViewBuilder private var mark: some View {
        if picked {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NudgeColor.paper)
                .frame(width: 24, height: 24).background(NudgeColor.ink, in: Circle())
        } else {
            Circle().strokeBorder(NudgeColor.ink.opacity(0.25), lineWidth: 1.5).frame(width: 24, height: 24)
        }
    }
}

/// Ticked, not ticked with a long name cut, ticked and faded (they can't come off), faded. For the gallery and the
/// snapshot test.
public struct FriendPickRowStates: View {
    public init() {}

    public var body: some View {
        FieldGroup {
            FriendPickRow(.sam, picked: true) {}
            FriendPickRow(Bubble.Person(name: "Nathaniel Featherstonehaugh-Cholmondeley"), picked: false) {}
            FriendPickRow(.mom, picked: true) {}.disabled(true)
            FriendPickRow(.leo, picked: false) {}.disabled(true)
        }
    }
}

/// Every state of the card's parts, for previews and the gallery.
struct PromiseCardStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            FieldRow(systemImage: "calendar", value: "Tue, Dec 8")
            FieldRow(systemImage: "calendar", value: "by Sat 28", trailing: .link("Move"))
            FieldRow(systemImage: "calendar", value: "Today", trailing: .locked)
            // A rhythm nudge's day: a long value beside a link, which wraps rather than cutting the link short.
            FieldRow(systemImage: "calendar", value: "Due tonight, from your rhythm", trailing: .link("Fixed"))
            FieldRow(systemImage: "cup.and.saucer", label: "Counts as", value: "Meet up")
            FieldRow(systemImage: "clock", value: "Add a time", trailing: .link("Optional"))
            PlanLine(people: [.sam], title: "Holiday party · 8 PM")
            PlanLine(people: [.priya, .leo], title: "Ice skating · 2 PM")
            PlanLine(people: [], title: "Go for a run · 7 AM")
            AlreadyOnDay(
                day: "Tue", plan: PlanLine(people: [.priya], title: "Go for a run · 7 AM"), addTitle: "Add Sam to it?",
                add: {}, open: {})
            AlreadyOnDay(
                day: "Tue", plan: PlanLine(people: [], title: "Go for a run"), addTitle: nil, add: {}, open: {})
            FriendPickRowStates()
        }
    }
}

#Preview("Card parts") {
    ScrollView { PromiseCardStates().padding(NudgeSpace.page) }.background(NudgeColor.background)
}

#Preview("Card parts, dark") {
    ScrollView { PromiseCardStates().padding(NudgeSpace.page) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}

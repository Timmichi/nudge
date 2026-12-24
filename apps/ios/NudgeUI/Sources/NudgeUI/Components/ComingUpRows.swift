import SwiftUI

/// One promise in a list of days (frame `ComingUp/promises`): who it's with, what, the line under it ("Meet up · 7 PM"),
/// and the promise stamp, on a white card.
public struct PromiseRow: View {
    let title: String
    let detail: String
    let people: [Bubble.Person]
    let repeats: String?
    let action: (() -> Void)?

    /// - Parameters:
    ///   - title: what, with who ("Dinner with Noah").
    ///   - detail: the kind and the time ("Meet up · 7 PM").
    ///   - people: the friends on it, the first leading. At most three photos show.
    ///   - repeats: how often it comes back ("Every Tue"), for VoiceOver; the row shows the repeat icon. Nil: it doesn't.
    ///   - action: opens its card; nil while there's nothing to open.
    public init(
        title: String, detail: String, people: [Bubble.Person], repeats: String? = nil, action: (() -> Void)? = nil
    ) {
        self.title = title
        self.detail = detail
        self.people = people
        self.repeats = repeats
        self.action = action
    }

    public var body: some View {
        if let action {
            Button(action: action) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: NudgeSpace.m) {
            RowFaces(people: people, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
                Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
            }
            Spacer(minLength: NudgeSpace.s)
            RepeatMarked(repeats: repeats != nil) { Stamp(kind: .promise, tint: NudgeColor.maroon) }
        }
        .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
        .frame(minHeight: 64)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        // A hairline, so the white card still reads on Coming up's plain white page.
        .overlay { RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.chipEdge, lineWidth: 1) }
        .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
        .accessibilityElement(children: .ignore)
        // Every name, since the title shortens several to "Sam +2".
        .accessibilityLabel(
            [title, detail, people.count > 1 ? PersonChip(people).spokenNames : nil, repeats].compactMap(\.self)
                .joined(separator: ", "))
    }
}

/// The friends on a row of Coming up: up to three photos, overlapped, the first on top.
struct RowFaces: View {
    let people: [Bubble.Person]
    let size: CGFloat

    var body: some View {
        let shown = people.prefix(3)
        HStack(spacing: -14) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                PersonPhoto(name: person.name, photo: person.photo, size: size)
                    .overlay {
                        if shown.count > 1 { Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5) }
                    }
                    .zIndex(Double(shown.count - index))
            }
        }
    }
}

/// The bell where a friend's face would be, for something that's just for you.
struct JustMeBell: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "bell").font(NudgeFont.label).foregroundStyle(NudgeColor.inkSoft)
            .frame(width: size, height: size).background(NudgeColor.field, in: Circle())
    }
}

/// The end of a day's row, with "this one repeats" beside its stamp or bell (spec 016, rule 9). The row says how often to
/// VoiceOver.
private struct RepeatMarked<Mark: View>: View {
    let repeats: Bool
    @ViewBuilder let mark: Mark
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest sizes it goes over the stamp or bell: beside it, it would take the words' room.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: NudgeSpace.s))
            : AnyLayout(HStackLayout(spacing: NudgeSpace.m))
        layout {
            if repeats {
                Image(systemName: "repeat").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
            }
            mark
        }
    }
}

/// A later month in a list of days (frames `ComingUp/promises` and `ComingUp/reminders · month open`): its name and how
/// many things are in it, opening to show its days under it.
public struct MonthRow: View {
    let name: String
    let count: Int
    let isOpen: Bool
    let action: () -> Void

    public init(name: String, count: Int, isOpen: Bool, action: @escaping () -> Void) {
        self.name = name
        self.count = count
        self.isOpen = isOpen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.s) {
                Text(name).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                Spacer(minLength: NudgeSpace.s)
                Text("\(count)").font(NudgeFont.label).foregroundStyle(NudgeColor.inkSoft)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(NudgeFont.caption)
                    .foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
            }
            .padding(.horizontal, NudgeSpace.l).frame(minHeight: 52)
            .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
            .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue("\(count) ahead, \(isOpen ? "expanded" : "collapsed")")
    }
}

/// One reminder in a list of days (frame `ComingUp/reminders · month open`, redrawn to sit beside `PromiseRow`; spec
/// 012, point 6 and decision 5): the friend's face, or a bell for Just me, what, the line under it ("For Noah"), and
/// on the right a small bell with its next ping ("9 AM", "Fri 9 AM"). Lighter than a promise: glass, not a white card.
public struct ReminderAheadRow: View {
    let what: String
    let detail: String
    let nextPing: String?
    let person: Bubble.Person?
    let repeats: String?
    let action: (() -> Void)?

    /// - Parameters:
    ///   - detail: "For Noah", or "Just me".
    ///   - nextPing: "9 AM", or "Fri 9 AM" when it's on another day; nil when no ping is left.
    ///   - person: the friend whose face shows; nil for Just me.
    ///   - repeats: how often it comes back ("Every day"), for VoiceOver; the row shows the repeat icon. Nil: it doesn't.
    ///   - action: opens its card; nil while there's nothing to open.
    public init(
        what: String, detail: String, nextPing: String?, person: Bubble.Person?, repeats: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.what = what
        self.detail = detail
        self.nextPing = nextPing
        self.person = person
        self.repeats = repeats
        self.action = action
    }

    public var body: some View {
        if let action {
            Button(action: action) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: NudgeSpace.m) {
            if let person {
                PersonPhoto(name: person.name, photo: person.photo, size: 40)
            } else {
                JustMeBell(size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(what).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
                Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
            }
            Spacer(minLength: NudgeSpace.s)
            if nextPing != nil || repeats != nil {
                RepeatMarked(repeats: repeats != nil) {
                    if let nextPing {
                        HStack(spacing: 4) {
                            Image(systemName: "bell.fill").font(NudgeFont.caption)
                            Text(nextPing).font(NudgeFont.caption)
                        }
                        .foregroundStyle(NudgeColor.inkSoft).fixedSize()
                    }
                }
            }
        }
        .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
        .frame(minHeight: 64)
        .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ["Reminder", what, detail, nextPing.map { "pings \($0)" }, repeats].compactMap(\.self)
                .joined(separator: ", "))
    }
}

/// Coming up's "No day yet" line (spec 012, "Smaller rules"): the reminders with no day, how many, the first few
/// titles, opening in place to show them under it. Shaped like the board's Repeating row; a bell with a slash, as
/// these never ping.
public struct NoDayYetRow: View {
    let whats: [String]
    let isOpen: Bool
    let action: () -> Void

    /// - Parameter whats: each reminder's what, in the list's order.
    public init(whats: [String], isOpen: Bool, action: @escaping () -> Void) {
        self.whats = whats
        self.isOpen = isOpen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                Image(systemName: "bell.slash").font(NudgeFont.label).foregroundStyle(NudgeColor.paper)
                    .frame(width: 40, height: 40).background(NudgeColor.inkSoft, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("No day yet · \(whats.count)").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    Text(whats.joined(separator: " · ")).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
                        .lineLimit(1)
                }
                Spacer(minLength: NudgeSpace.s)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(NudgeFont.caption)
                    .foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
            }
            .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
            .frame(minHeight: 64)
            .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
            .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("No day yet")
        .accessibilityValue(Self.spoken(count: whats.count, isOpen: isOpen))
    }

    /// What VoiceOver reads after the name: "1 reminder, collapsed", "2 reminders, expanded".
    static func spoken(count: Int, isOpen: Bool) -> String {
        "\(count) \(count == 1 ? "reminder" : "reminders"), \(isOpen ? "expanded" : "collapsed")"
    }
}

/// Reminders in Coming up: No day yet shut and open (its rows have no ping left), a friend's with its next ping, Just
/// me, one on another day and a long one, beside a promise to show the two weights. In parts, so each snapshot stays under
/// the 200 KB image limit.
public struct ComingUpRemindersStates: View {
    public enum Part: Sendable { case all, noDayYet, days }

    let part: Part
    @State private var open = true

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            if part != .days { noDayYet }
            if part != .noDayYet { days }
        }
    }

    @ViewBuilder private var noDayYet: some View {
        NoDayYetRow(whats: ["Find a new dentist", "Ask Noah about his flight"], isOpen: false) {}
        NoDayYetRow(whats: ["Find a new dentist", "Ask Noah about his flight"], isOpen: open) { open.toggle() }
        if open {
            ReminderAheadRow(what: "Find a new dentist", detail: "Just me", nextPing: nil, person: nil) {}
            ReminderAheadRow(
                what: "Ask Noah about his flight", detail: "For Noah", nextPing: nil,
                person: Bubble.Person(name: "Noah", photo: SampleFace.named("noah")))
        }
    }

    @ViewBuilder private var days: some View {
        PromiseRow(
            title: "Dinner with Noah", detail: "Meet up · 7 PM",
            people: [Bubble.Person(name: "Noah", photo: SampleFace.named("noah"))])
        ReminderAheadRow(
            what: "Order Leo's gift", detail: "For Leo", nextPing: "9 AM", person: Bubble.Person(name: "Leo")
        ) {}
        ReminderAheadRow(what: "Take the bins out", detail: "Just me", nextPing: "8 PM", person: nil) {}
        ReminderAheadRow(
            what: "Send Sam the photos", detail: "For Sam", nextPing: "Fri 9 AM",
            person: Bubble.Person(name: "Sam Lee", photo: SampleFace.named("sam")))
        ReminderAheadRow(
            what: "Ask Priya which flat she picked and send the moving van number", detail: "For Priya",
            nextPing: "Sat 9 AM", person: Bubble.Person(name: "Priya", photo: SampleFace.named("priya")))
    }
}

#Preview("Coming up reminders") {
    ComingUpRemindersStates().padding(NudgeSpace.l).background(NudgeColor.softPage)
}

#Preview("Coming up reminders, dark") {
    ComingUpRemindersStates().padding(NudgeSpace.l).background(NudgeColor.softPage).preferredColorScheme(.dark)
}

/// The rows as the Coming up frames draw them: one friend, two, a long title, then the months.
struct ComingUpRowsStates: View {
    @State private var january = true

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            PromiseRow(
                title: "Dinner with Noah", detail: "Meet up · 7 PM",
                people: [Bubble.Person(name: "Noah", photo: SampleFace.named("noah"))]
            ) {}
            PromiseRow(
                title: "Basketball with Sam & Priya", detail: "Play · 10 AM",
                people: [
                    Bubble.Person(name: "Sam Lee"), Bubble.Person(name: "Priya", photo: SampleFace.named("priya")),
                ]
            ) {}
            PromiseRow(
                title: "Help Leo carry everything into the new flat on the fourth floor", detail: "Help",
                people: [Bubble.Person(name: "Leo")])
            MonthRow(name: "December", count: 1, isOpen: false) {}
            MonthRow(name: "January", count: 2, isOpen: january) { january.toggle() }
            if january {
                PromiseRow(title: "Ski trip with Sam", detail: "Meet up", people: [Bubble.Person(name: "Sam Lee")])
            }
            MonthRow(name: "January 2028", count: 12, isOpen: false) {}
        }
    }
}

#Preview("Coming up rows") {
    ComingUpRowsStates().padding(NudgeSpace.l).background(NudgeColor.softPage)
}

#Preview("Coming up rows, dark") {
    ComingUpRowsStates().padding(NudgeSpace.l).background(NudgeColor.softPage).preferredColorScheme(.dark)
}

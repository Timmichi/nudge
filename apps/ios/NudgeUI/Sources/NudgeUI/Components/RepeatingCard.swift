import SwiftUI

/// Everything that repeats, on top of Coming up's list (spec 016, rule 9; board "Exploring · repeats and new day, no
/// date strips", frame 12): how many, opening in place to show each one in the same card.
public struct RepeatingCard<Rows: View>: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void
    let rows: Rows

    /// - Parameters:
    ///   - action: opens or shuts it.
    ///   - rows: a `RepeatRow` for each one.
    public init(count: Int, isOpen: Bool, action: @escaping () -> Void, @ViewBuilder rows: () -> Rows) {
        self.count = count
        self.isOpen = isOpen
        self.action = action
        self.rows = rows()
    }

    public var body: some View {
        FieldGroup {
            header
            if isOpen { rows }
        }
    }

    private var header: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                Image(systemName: "repeat").font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                // At the largest text it shrinks to its line, where the word would break in two.
                Text("Repeating · \(count)").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(NudgeFont.caption)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.s).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Repeating")
        .accessibilityValue(
            "\(count) \(count == 1 ? "repeat" : "repeats"), \(isOpen ? "expanded" : "collapsed")")
    }
}

/// One thing that repeats, in the `RepeatingCard`: who it's with, what, who and how often under it, and when it's next.
public struct RepeatRow: View {
    let what: String
    let detail: String
    let next: String
    let time: String?
    let people: [Bubble.Person]
    let action: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - detail: who and how often ("Just me · Every day", "With Priya · Every Tue"). It takes the lines it
    ///     needs beside `next`, so how often always shows whole.
    ///   - next: "Next: tomorrow", "Next: Sun, Dec 27". Never cut.
    ///   - time: "9 AM"; nil when it has none.
    ///   - people: the friends on it, the first leading. At most three photos show; empty is Just me's bell.
    ///   - action: opens its card; nil while there's nothing to open.
    public init(
        what: String, detail: String, next: String, time: String?, people: [Bubble.Person],
        action: (() -> Void)? = nil
    ) {
        self.what = what
        self.detail = detail
        self.next = next
        self.time = time
        self.people = people
        self.action = action
    }

    public var body: some View {
        if let action {
            Button(action: action) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: NudgeSpace.m) {
            if people.isEmpty {
                // It stops growing where it would leave its circle, which keeps its size as a face does.
                JustMeBell(size: 36).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                RowFaces(people: people, size: 36)
            }
            // The words are fixed to the height they need, or the line under what ends in "…" beside the space it was
            // to wrap into.
            if isStacked {
                VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                    words
                    whenNext(.leading)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                words.fixedSize(horizontal: false, vertical: true)
                whenNext(.trailing).fixedSize()
            }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, 10)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        // Every name, since the line under what shortens several to "Sam +2".
        .accessibilityLabel(
            [what, detail, people.count > 1 ? PersonChip(people).spokenNames : nil, next, time].compactMap(\.self)
                .joined(separator: ", "))
    }

    /// With text larger than the standard size, when it's next goes under the words. Beside them it would squeeze
    /// even "With Priya · Every Tue", and at the largest sizes leave a few letters.
    private var isStacked: Bool { typeSize > .large }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(what).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
            Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func whenNext(_ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(next).font(NudgeFont.link).foregroundStyle(NudgeColor.ink)
            if let time { Text(time).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft) }
        }
    }
}

/// What repeats in Coming up, for previews, the gallery and the snapshot tests: the card shut and open as frame 12
/// draws it; one with long words, several friends and no time; and days with the repeat icon. In parts, so each snapshot
/// stays under the 200 KB image limit.
public struct RepeatingStates: View {
    public enum Part: Sendable { case card, long, days }

    let part: Part
    @State private var open = true

    public init(_ part: Part) { self.part = part }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            switch part {
            case .card: card
            case .long: long
            case .days: days
            }
        }
    }

    @ViewBuilder private var card: some View {
        RepeatingCard(count: 3, isOpen: false) {
        } rows: {
        }
        RepeatingCard(count: 3, isOpen: open) {
            withAnimation(NudgeMotion.settle) { open.toggle() }
        } rows: {
            RepeatRow(
                what: "Take vitamins", detail: "Just me · Every day", next: "Next: tomorrow", time: "9 AM", people: []
            ) {}
            RepeatRow(
                what: "Call Mom", detail: "For Mom · Every Sun", next: "Next: Sun, Dec 27", time: "10 AM",
                people: [.mom]
            ) {}
            RepeatRow(
                what: "Gym", detail: "With Priya · Every Tue", next: "Next: Tue, Dec 29", time: "6 PM",
                people: [.priya]
            ) {}
        }
    }

    private var long: some View {
        RepeatingCard(count: 4, isOpen: true) {
        } rows: {
            RepeatRow(
                what: "Read the bible together before everyone leaves for work",
                detail: "With Priya +2 · Every 2 weeks on Mon, Wed, Fri", next: "Next: Wed, Dec 30", time: "10:30 AM",
                people: [.priya, .noah, .sam])
            RepeatRow(
                what: "Basketball", detail: "With Sam & Noah · Every Sat", next: "Next: Sat, Dec 26", time: nil,
                people: [.sam, .noah])
            RepeatRow(what: "Rent", detail: "Just me · Every month", next: "Next: today", time: nil, people: [])
            RepeatRow(
                what: "Book club", detail: "With Priya +2 · Every month on the 22nd", next: "Next: Fri, Jan 22",
                time: "7 PM", people: [.priya, .noah, .sam])
        }
    }

    @ViewBuilder private var days: some View {
        ReminderAheadRow(
            what: "Take vitamins", detail: "Just me", nextPing: "9 AM", person: nil, repeats: "Every day"
        ) {}
        ReminderAheadRow(
            what: "Send Mom the photos from the weekend at the lake", detail: "For Mom", nextPing: "Sat 10 AM",
            person: .mom, repeats: "Every Sun")
        ReminderAheadRow(what: "Water the plants", detail: "Just me", nextPing: nil, person: nil, repeats: "Every Fri")
        PromiseRow(title: "Gym with Priya", detail: "Meet up · 6 PM", people: [.priya], repeats: "Every Tue") {}
        PromiseRow(
            title: "Read the bible together with Sam & Noah", detail: "Meet up · 10:30 AM", people: [.sam, .noah],
            repeats: "Every 2 weeks on Mon, Wed, Fri")
    }
}

#Preview("Repeating") {
    ScrollView { RepeatingStatesPreview() }.background(NudgeColor.softPage)
}

#Preview("Repeating, dark") {
    ScrollView { RepeatingStatesPreview() }.background(NudgeColor.softPage).preferredColorScheme(.dark)
}

#Preview("Repeating, largest text") {
    ScrollView { RepeatingStatesPreview() }.background(NudgeColor.softPage).dynamicTypeSize(.accessibility5)
}

private struct RepeatingStatesPreview: View {
    var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            RepeatingStates(.card)
            RepeatingStates(.long)
            RepeatingStates(.days)
        }
        .padding(NudgeSpace.l)
    }
}

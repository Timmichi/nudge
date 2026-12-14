import SwiftUI

/// One promise in a list of days (frame `ComingUp/promises`): who it's with, what, the line under it ("Meet up · 7 PM"),
/// and the promise stamp, on a white card. A promise to yourself shows the plain face instead of photos.
public struct PromiseRow: View {
    let title: String
    let detail: String
    let people: [Bubble.Person]
    let action: (() -> Void)?

    /// - Parameters:
    ///   - title: what, with who ("Dinner with Noah").
    ///   - detail: the kind and the time ("Meet up · 7 PM").
    ///   - people: the friends on it, the first leading; empty for a promise to yourself. At most three photos show.
    ///   - action: opens its card; nil while there's nothing to open.
    public init(title: String, detail: String, people: [Bubble.Person], action: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.people = people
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
            faces
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink).lineLimit(2)
                Text(detail).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
            }
            Spacer(minLength: NudgeSpace.s)
            Stamp(kind: .promise, tint: NudgeColor.maroon)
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
            [title, detail, people.count > 1 ? PersonChip(people).spokenNames : nil].compactMap(\.self).joined(
                separator: ", "))
    }

    @ViewBuilder private var faces: some View {
        if people.isEmpty {
            Face(image: nil, size: 40)
        } else {
            let shown = people.prefix(3)
            HStack(spacing: -14) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                    PersonPhoto(name: person.name, photo: person.photo, size: 40)
                        .overlay {
                            if shown.count > 1 { Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5) }
                        }
                        .zIndex(Double(shown.count - index))
                }
            }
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

/// The rows as the Coming up frames draw them: one friend, two, a promise to yourself, a long title, then the months.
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
            PromiseRow(title: "Go for a run", detail: "Just you · 7 AM", people: [])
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
    ComingUpRowsStates().padding(NudgeSpace.l).background(NudgeColor.plainPage)
}

#Preview("Coming up rows, dark") {
    ComingUpRowsStates().padding(NudgeSpace.l).background(NudgeColor.plainPage).preferredColorScheme(.dark)
}

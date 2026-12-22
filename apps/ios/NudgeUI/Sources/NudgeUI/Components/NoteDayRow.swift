import SwiftUI

/// One day's note in the Notes list (frame `Notes/list`, FINAL): its title, the first words of its lines, and the faces
/// of the friends its lines are tagged to. A renamed note ("Camping plan") puts its day in ink before the first words.
/// Rows go inside a `SettingsGroup`, which draws the white card and the lines between them, as on the board.
public struct NoteDayRow: View {
    let title: String
    let day: String?
    let firstWords: String
    let people: [Bubble.Person]
    let action: () -> Void

    /// - Parameters:
    ///   - title: "Today", "Monday, Nov 23", or the name you gave it ("Camping plan").
    ///   - day: "Sat, Nov 21", only when the title isn't the day.
    ///   - firstWords: the start of its lines, on one line ("Knee surgery, Figma job, garden photos").
    ///   - people: the friends its lines are tagged to; at most 3 faces show.
    ///   - action: opens the day's page.
    public init(
        title: String, day: String? = nil, firstWords: String, people: [Bubble.Person], action: @escaping () -> Void
    ) {
        self.title = title
        self.day = day
        self.firstWords = firstWords
        self.people = people
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NudgeFont.body(16.5, .bold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                    under.font(NudgeFont.body(14, .regular, relativeTo: .subheadline)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                faces
            }
            .padding(.vertical, NudgeSpace.m).frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, day, firstWords].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(people.isEmpty ? "" : "About \(PersonChip(people).spokenNames)")
    }

    /// The line under the title: the day in ink, then the first words.
    private var under: Text {
        let words = Text(firstWords).foregroundStyle(NudgeColor.inkSoft)
        guard let day else { return words }
        return Text("\(Text(day).foregroundStyle(NudgeColor.ink))  \(words)")
    }

    private var faces: some View {
        let shown = people.prefix(3)
        return HStack(spacing: -8) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                PersonPhoto(name: person.name, photo: person.photo, size: 28)
                    .overlay { Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5) }
                    .zIndex(Double(shown.count - index))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The board's list (`Notes/list`): This week, then Earlier, for the gallery, the previews and the snapshot test.
public struct NoteDayRowStates: View {
    public init() {}

    private static let jane = Bubble.Person(name: "Jane Park")

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            ListHeader("This week")
            SettingsGroup {
                NoteDayRow(
                    title: "Today", firstWords: "Knee surgery, Figma job, garden photos",
                    people: [.noah, .priya, .mom]
                ) {}
                NoteDayRow(title: "Monday, Nov 23", firstWords: "Sam's 10K is on Dec 6", people: [.sam]) {}
                NoteDayRow(
                    title: "Camping plan", day: "Sat, Nov 21", firstWords: "Big Basin, site 14", people: [.sam, .noah]
                ) {}
            }
            ListHeader("Earlier")
            SettingsGroup {
                NoteDayRow(title: "Thursday, Nov 19", firstWords: "Noah has a cold", people: [.noah]) {}
                NoteDayRow(title: "Thursday, Nov 12", firstWords: "Need to try that lemon pasta recipe", people: []) {}
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Notes list") {
    ScrollView { NoteDayRowStates().padding(20) }.nudgeSoftPage()
}

#Preview("Notes list, dark") {
    ScrollView { NoteDayRowStates().padding(20) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Notes list, large text") {
    ScrollView { NoteDayRowStates().padding(20) }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

import SwiftUI

/// One note in the Notes list (spec 015, "One running list"; board "Notes as one list", approved 2026-12-22): its
/// words, cut at 3 lines with "More" under them when there are more, then who it's about and its dates. A tap anywhere
/// opens the note. Rows go inside a `SettingsGroup`, one group a day, under a `NoteDayLabel`.
public struct NoteRow: View {
    let words: String
    /// The words with each finished sentence running on to the next line's, so a note cut short reads as one piece.
    let flowing: String
    let tags: [NoteTag]
    let dates: [NoteDate]
    let action: () -> Void
    /// The reader's text size, on the same curve as the words.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    /// The most lines a note shows in the list.
    static let lines = 3
    /// Far more than 3 lines hold: a note can be 20,000 characters long, too many to lay out on every row.
    static let most = 600

    /// - Parameters:
    ///   - words: the note's lines, each on its own.
    ///   - action: opens the note.
    public init(words: String, tags: [NoteTag] = [], dates: [NoteDate] = [], action: @escaping () -> Void) {
        let some = String(words.prefix(Self.most))
        self.words = some
        flowing = some.replacing(/([.!?])\n/) { "\($0.output.1) " }
        self.tags = tags
        self.dates = dates
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            NoteLine(tags: tags, dates: dates, addSpot: .never, act: nil) {
                // Chosen while it's laid out, so "More" never arrives a frame late and pushes the list down.
                TallestFirst(tallest: (CGFloat(Self.lines) + 0.5) * ActionBox.lineHeight(textScale)) {
                    ViewThatFits(in: .vertical) {
                        text(words)
                        text(flowing)
                        VStack(alignment: .leading, spacing: 3) {
                            text(flowing).lineLimit(Self.lines)
                            Text("More").font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
                                .foregroundStyle(NudgeColor.inkSoft)
                        }
                    }
                }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityValue(spoken)
        .accessibilityHint("Opens the note")
    }

    private func text(_ words: String) -> some View {
        Text(words).font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    /// Who it's about and its dates, as VoiceOver says them after the words.
    private var spoken: String {
        let about = tags.map { tag in
            switch tag.kind {
            case .friend(let person, _): person.calledBy
            case .me: "you"
            case .unsure(let said, _), .who(let said, _): "\(said), not sure who"
            }
        }
        return ((about.isEmpty ? [] : ["About \(about.formatted())"]) + dates.map(\.shown)).joined(separator: ", ")
    }
}

/// Offers its one view `tallest` points of height, whatever room there is, and is as tall as the view answers.
private struct TallestFirst: Layout {
    let tallest: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: tallest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: tallest))
    }
}

/// A day over its notes, small and grey: "Today", "Sunday, Dec 20". Only a label.
public struct NoteDayLabel: View {
    let day: String

    public init(_ day: String) { self.day = day }

    public var body: some View {
        Text(day).font(NudgeFont.body(14, .bold, relativeTo: .subheadline)).foregroundStyle(NudgeColor.inkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The board's list ("Notes as one list", 1 and 3): two notes in one day; one cut at 3 lines with More; one about
/// nobody. For the gallery, the previews and the snapshot test.
public struct NoteRowStates: View {
    public init() {}

    private static func tag(_ id: String, _ person: Bubble.Person) -> NoteTag {
        .init(id: id, .friend(person, pips: nil))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            NoteDayLabel("Today")
            SettingsGroup {
                NoteRow(
                    words: "Noah has a job interview on Tuesday", tags: [Self.tag("1", .noah)],
                    dates: [.init(shown: "Tue, Dec 29", reading: "", sure: true)]
                ) {}
                NoteRow(words: "Mom's knee is a lot better. She walked to the shop.", tags: [Self.tag("2", .mom)]) {}
            }
            NoteDayLabel("Saturday, Dec 12").padding(.top, NudgeSpace.s)
            SettingsGroup {
                NoteRow(
                    words: "Camping with Noah and Sam at Big Basin. Noah brought the good stove and made breakfast for "
                        + "everyone, and we got lost on the way back from the falls.\nNoah wants to do this every year.",
                    tags: [Self.tag("3", .noah), Self.tag("4", .sam)]
                ) {}
                NoteRow(words: "Need to try that lemon pasta recipe") {}
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Notes in the list") {
    ScrollView { NoteRowStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage()
}

#Preview("Notes in the list, dark") {
    ScrollView { NoteRowStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Notes in the list, large text") {
    ScrollView { NoteRowStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

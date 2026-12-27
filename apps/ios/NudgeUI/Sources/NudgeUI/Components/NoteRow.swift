import SwiftUI

/// One note in the Notes list (spec 015, "One running list"; board "Notes, every step", approved 2026-12-23): its words,
/// cut at 3 lines with "More" under them when there are more, its dates under those, and at the right the small faces of
/// who it's about. A tap anywhere opens the note. Rows go inside a `SettingsGroup`, one group a day, under a
/// `NoteDayLabel`.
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
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    // Chosen while it's laid out, so "More" never arrives a frame late and pushes the list down.
                    TallestFirst(tallest: (CGFloat(Self.lines) + 0.5) * ActionBox.lineHeight(textScale)) {
                        ViewThatFits(in: .vertical) {
                            text(words)
                            text(flowing)
                            VStack(alignment: .leading, spacing: 3) {
                                text(flowing).lineLimit(Self.lines)
                                Text("More").font(NudgeFont.body(13.5, .bold, relativeTo: .subheadline))
                                    .foregroundStyle(NudgeColor.inkSoft)
                            }
                        }
                    }
                    if !dates.isEmpty { NoteDatesLine(dates: dates) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                NoteFaces(tags: tags)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityValue(spoken)
        .accessibilityHint("Opens the note")
    }

    private func text(_ words: String) -> some View {
        Text(words).font(NoteLineFont.row).foregroundStyle(NudgeColor.ink)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    /// Who it's about and its dates, as VoiceOver says them after the words.
    private var spoken: String {
        let about = tags.map { tag in
            switch tag.kind {
            case .friend(let person, _): person.calledBy
            case .me: "you"
            case .unsure(let said, _), .who(let said, _), .whoNoGuess(let said): "\(said), not sure who"
            }
        }
        return ((about.isEmpty ? [] : ["About \(about.formatted())"]) + dates.map(\.shown)).joined(separator: ", ")
    }
}

/// A note's dates on one quiet line, with the "?" of one Nudge guessed.
struct NoteDatesLine: View {
    let dates: [NoteDate]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "calendar").font(.system(size: 11, weight: .semibold))
            Text(dates.map { $0.sure ? $0.shown : "\($0.shown)?" }.joined(separator: " · "))
                .multilineTextAlignment(.leading)
        }
        .font(NudgeFont.body(13.5, .medium, relativeTo: .footnote))
        .foregroundStyle(NudgeColor.inkSoft)
    }
}

/// Who a note is about, as small faces that overlap: up to `most`, then "+2". One Nudge isn't sure of ("Sam?") waits on
/// the note's own page.
struct NoteFaces: View {
    let tags: [NoteTag]
    static let most = 3
    /// A face inside its white ring: 26 pt with it.
    static let size: CGFloat = 23

    var body: some View {
        let sure = tags.filter { tag in
            switch tag.kind {
            case .friend, .me: true
            case .unsure, .who, .whoNoGuess: false
            }
        }
        if !sure.isEmpty {
            HStack(spacing: -8) {
                ForEach(sure.prefix(Self.most)) { tag in
                    face(tag).padding(1.5).background(Circle().fill(NudgeColor.paper))
                }
                if sure.count > Self.most {
                    Text("+\(sure.count - Self.most)").font(NudgeFont.body(12, .bold, relativeTo: .caption))
                        .foregroundStyle(NudgeColor.inkSoft).padding(.leading, 11)
                }
            }
        }
    }

    @ViewBuilder private func face(_ tag: NoteTag) -> some View {
        if case .friend(let person, _) = tag.kind {
            PersonPhoto(name: person.name, photo: person.photo, size: Self.size)
        } else {
            Image(systemName: "person.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(NudgeColor.paper)
                .frame(width: Self.size, height: Self.size).background(Circle().fill(NudgeColor.ink))
        }
    }
}

/// Offers its one view `tallest` points of height, whatever room there is, and is as tall as the view answers.
struct TallestFirst: Layout {
    let tallest: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: tallest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: tallest))
    }
}

/// A day over its notes, small and grey: "Today", "Sunday, Dec 20". Only a label. On a note's own page, "Saved" shows at
/// its right once the words are on the server.
public struct NoteDayLabel: View {
    let day: String
    let saved: Bool?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameter saved: the note's words are on the server; nil in the list, where nothing is being typed.
    public init(_ day: String, saved: Bool? = nil) {
        self.day = day
        self.saved = saved
    }

    public var body: some View {
        // The largest text leaves no room beside the day, which would break inside a word.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NudgeSpace.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NudgeSpace.s))
        layout {
            Text(day).font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let saved {
                // Its room is always kept, so the day never moves when it shows.
                Text("\(Image(systemName: "checkmark")) Saved")
                    .font(NudgeFont.body(13.5, .medium, relativeTo: .subheadline)).fixedSize()
                    .opacity(saved ? 1 : 0).accessibilityHidden(!saved).accessibilityLabel("Saved")
            }
        }
        .foregroundStyle(NudgeColor.inkSoft)
    }
}

/// The board's list ("Notes, every step", 1): two notes in one day; one cut at 3 lines with More; one about nobody; one
/// about more friends than it has faces for, with a day Nudge guessed. For the gallery, the previews and the snapshot
/// test.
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
                NoteRow(
                    words: "Everyone wants to go to the lake next month",
                    tags: [
                        Self.tag("5", .noah), Self.tag("6", .priya), Self.tag("7", .sam), Self.tag("8", .mom),
                        Self.tag("9", .leo),
                    ],
                    dates: [.init(shown: "January", reading: "")]
                ) {}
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

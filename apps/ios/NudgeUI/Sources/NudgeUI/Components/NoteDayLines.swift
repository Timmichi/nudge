import SwiftUI

/// Some of one day's note lines, in a white card under the day (frame `Friend/tagged-lines`, FINAL): the day, or the
/// name you gave the note with its day, then **Open ›**, then each line after a dot. A friend's lines and search results
/// on Notes both show this way, newest day first. Open goes to the day's page at its first line shown; tapping a line
/// goes to that line.
public struct NoteDayLines: View {
    let title: String
    let lines: [Line]
    let matching: [String]
    let open: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - title: "Tuesday, Nov 24", or "Camping plan · Sat, Nov 21" for a note you named.
    ///   - lines: the day's lines to show, in their order on the page.
    ///   - matching: the words searched for; where a line has them they show in bold. Empty outside search.
    ///   - open: the day's page, scrolled to the line with this id.
    public init(title: String, lines: [Line], matching: [String] = [], open: @escaping (String) -> Void) {
        self.title = title
        self.lines = lines
        self.matching = matching
        self.open = open
    }

    public struct Line: Identifiable, Sendable {
        public let id: String
        public let text: String

        public init(id: String, text: String) {
            self.id = id
            self.text = text
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if let first = lines.first { open(first.id) }
            } label: {
                // At the largest text sizes the day takes its own lines, with Open under it.
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NudgeSpace.xs))
                layout {
                    Text(title).font(NudgeFont.body(13, .heavy, relativeTo: .footnote))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
                        Text("Open").font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                        Image(systemName: "chevron.right").font(NudgeFont.body(12, .semibold, relativeTo: .footnote))
                            .foregroundStyle(NudgeColor.quiet)
                    }
                }
                .foregroundStyle(NudgeColor.inkSoft).frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(title)")
            .accessibilityAddTraits(.isHeader)
            ForEach(lines) { line in
                // Top, not baseline: the dot and the words share a font, and an HStack on the baseline of words that
                // wrap was measured one height and drawn another at large text sizes.
                HStack(alignment: .top, spacing: 10) {
                    Text("•").foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
                    Text(words(line.text)).foregroundStyle(NudgeColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(NudgeFont.body(16, .regular, relativeTo: .body))
                .contentShape(Rectangle())
                .onTapGesture { open(line.id) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens your note")
                .accessibilityAction { open(line.id) }
            }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.s).padding(.bottom, NudgeSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Always as tall as its words: a list never squeezes a card so its lines run out of it.
        .fixedSize(horizontal: false, vertical: true)
        .background(NudgeColor.settingsCard, in: card)
        .overlay(card.strokeBorder(NudgeColor.settingsCardEdge))
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.row) }

    /// The line, with each word searched for in bold wherever it shows, in any case.
    private func words(_ text: String) -> AttributedString {
        var shown = AttributedString(text)
        for word in matching where !word.isEmpty {
            var from = shown.startIndex
            while let found = shown[from...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                shown[found].inlinePresentationIntent = .stronglyEmphasized
                from = found.upperBound
            }
        }
        return shown
    }
}

/// The board's three days (`Friend/tagged-lines`), then a search for "knee" with its word in bold, for the gallery,
/// the previews and the snapshot test.
public struct NoteDayLinesStates: View {
    let longestOnly: Bool

    /// - Parameter longestOnly: only the named note and the search hit, the longest words, for the largest text size.
    public init(longestOnly: Bool = false) { self.longestOnly = longestOnly }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            if !longestOnly {
                NoteDayLines(
                    title: "Tuesday, Nov 24",
                    lines: [
                        .init(id: "1", text: "Knee surgery on Tuesday, he's nervous"),
                        .init(id: "2", text: "His sister Lena visits in December"),
                    ]
                ) { _ in }
            }
            NoteDayLines(
                title: "Camping plan · Sat, Nov 21",
                lines: [.init(id: "3", text: "Big Basin, site 14. He has the tent")]
            ) { _ in }
            if !longestOnly {
                NoteDayLines(
                    title: "Thursday, Nov 19", lines: [.init(id: "4", text: "Has a cold, started over the weekend")]
                ) { _ in }
            }
            NoteDayLines(
                title: "Monday, Nov 30",
                lines: [
                    .init(id: "5", text: "Noah's knee is healing well, back to walking without the brace by Friday")
                ],
                matching: ["knee"]
            ) { _ in }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("A friend's lines by day") {
    ScrollView { NoteDayLinesStates().padding(20) }.nudgeSoftPage()
}

#Preview("A friend's lines by day, dark") {
    ScrollView { NoteDayLinesStates().padding(20) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("A friend's lines by day, largest text") {
    ScrollView { NoteDayLinesStates().padding(20) }.nudgeSoftPage().dynamicTypeSize(.accessibility5)
}

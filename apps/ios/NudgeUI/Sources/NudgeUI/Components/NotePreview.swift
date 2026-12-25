import SwiftUI

/// A note held in the list, lifted up to read (spec 015, "One running list"; board "Hold a note for a quick look",
/// 2026-12-23): its day, the faces of who it's about, its words as on the note's page, and its dates. As tall as the
/// note; a very long one stops at `tallest` and fades out. For the row's `.contextMenu`.
public struct NotePreview: View {
    let day: String
    let words: String
    let tags: [NoteTag]
    let dates: [NoteDate]

    static let tallest: CGFloat = 400
    /// More than `tallest` holds, of a note that can be 20,000 characters long.
    static let most = 2_000

    public init(day: String, words: String, tags: [NoteTag] = [], dates: [NoteDate] = []) {
        self.day = day
        self.words = String(words.prefix(Self.most))
        self.tags = tags
        self.dates = dates
    }

    public var body: some View {
        TallestFirst(tallest: Self.tallest) {
            ViewThatFits(in: .vertical) {
                note
                // At its own height, or the day is cut to one line at large text on a small phone.
                note.fixedSize(horizontal: false, vertical: true).frame(height: Self.tallest, alignment: .top)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 0.97)],
                            startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        // Not the list's own card: in dark that one is see-through, and the list would show behind these words.
        .background(NudgeColor.paper)
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.s) {
                NoteDayLabel(day)
                NoteFaces(tags: tags)
            }
            // As tall with no faces.
            .frame(minHeight: NoteFaces.size + 3)
            Text(words).font(NoteLineFont.words).lineSpacing(NoteLineFont.pageSpacing).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !dates.isEmpty { NoteDatesLine(dates: dates) }
        }
        .padding(NudgeSpace.l + NudgeSpace.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The board's previews: a short note with a date, a long one that fades out, and one about nobody. For the gallery, the
/// previews and the snapshot test.
public struct NotePreviewStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            NotePreview(
                day: "Today", words: "Noah has a job interview on Tuesday",
                tags: [.init(id: "1", .friend(.noah, pips: nil))],
                dates: [.init(shown: "Tue, Dec 29", reading: "", sure: true)])
            NotePreview(
                day: "Sunday, Dec 20",
                words: "Camping with Noah and Sam at Big Basin. Noah brought the good stove and made breakfast for "
                    + "everyone, and we got lost on the way back from the falls.\n\nSam told us he's thinking about "
                    + "moving to Portland in the spring. He hasn't told his sister yet, so keep it quiet.\n\nNoah wants "
                    + "to do this every year. Next time we go in June, when the water is warmer, and we book the site "
                    + "by the river early.",
                tags: [.init(id: "2", .friend(.noah, pips: nil)), .init(id: "3", .friend(.sam, pips: nil))])
            NotePreview(day: "Friday, Dec 18", words: "Need to try that lemon pasta recipe")
        }
        .clipShape(.rect(cornerRadius: NudgeRadius.row))
    }
}

#Preview("Note held in the list") {
    ScrollView { NotePreviewStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage()
}

#Preview("Note held in the list, dark") {
    ScrollView { NotePreviewStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().preferredColorScheme(.dark)
}

import SwiftUI

/// The first time in Notes, with none written yet (board "Notes, every step", 10, approved 2026-12-23): what Notes
/// is for, and examples to follow, each with the face of who it's about, as a saved note has (Tim, 2026-12-31). A tap
/// opens a new note with its words, to change.
public struct NoteExamples: View {
    public typealias Example = (words: String, about: Bubble.Person?)

    let examples: [Example]
    let use: (String) -> Void

    public init(_ examples: [Example], use: @escaping (String) -> Void) {
        self.examples = examples
        self.use = use
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("Write down what your friends tell you, and Nudge can bring it up at the right time.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            NoteDayLabel("For example").padding(.top, NudgeSpace.s)
            ForEach(examples, id: \.words) { example in
                Button {
                    use(example.words)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Text(example.words).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        NoteFaces(tags: example.about.map { [NoteTag(id: "about", .friend($0, pips: nil))] } ?? [])
                    }
                    .padding(.horizontal, 18).padding(.vertical, NudgeSpace.m)
                    .background(NudgeColor.noteTag, in: RoundedRectangle(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a new note with these words")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The first time's words and examples, for the gallery, the previews and the snapshot test.
public struct NoteExamplesStates: View {
    public init() {}

    public var body: some View {
        NoteExamples([
            ("Noah has an interview on Tuesday, then morning buns at Tartine", .noah),
            ("Priya loves the tea leaf salad at Burma Superstar", .priya),
            ("Mom wants to see the sea lions at Pier 39", .mom),
        ]) { _ in }
    }
}

#Preview("First time") { NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage() }

#Preview("First time, dark") {
    NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage().preferredColorScheme(.dark)
}

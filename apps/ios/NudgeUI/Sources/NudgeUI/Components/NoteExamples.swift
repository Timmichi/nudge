import SwiftUI

/// The first time in Notes, with none written yet (board "Notes, every step", 10, approved 2026-12-23): what Notes
/// is for, and examples to follow. A tap opens a new note with its words, to change.
public struct NoteExamples: View {
    let examples: [String]
    let use: (String) -> Void

    public init(_ examples: [String], use: @escaping (String) -> Void) {
        self.examples = examples
        self.use = use
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("Write down what your friends tell you, and Nudge can bring it up at the right time.")
                .font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            NoteDayLabel("For example").padding(.top, NudgeSpace.s)
            ForEach(examples, id: \.self) { example in
                Button {
                    use(example)
                } label: {
                    Text(example).font(NudgeFont.body(16, .medium, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                        .multilineTextAlignment(.leading)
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
        NoteExamples(["Noah has an interview on Tuesday", "Priya can't eat peanuts", "Mom wants to see the lights"]) {
            _ in
        }
    }
}

#Preview("First time") { NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage() }

#Preview("First time, dark") {
    NoteExamplesStates().padding(NudgeChrome.headerSide).nudgeSoftPage().preferredColorScheme(.dark)
}

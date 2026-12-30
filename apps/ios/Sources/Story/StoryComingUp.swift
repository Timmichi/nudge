import NudgeUI
import SwiftUI

/// What your friend has coming up, in your own words, and when. It goes in your notes and decides when Nudge is back.
struct StoryComingUp: View {
    let flow: StoryFlow
    @State private var words: String
    @FocusState private var isTyping: Bool

    static let limit = TypedLimit(most: 60, counterFrom: 50)

    init(flow: StoryFlow) {
        self.flow = flow
        _words = State(initialValue: flow.news)
    }

    private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        StoryPage(
            title: "What does \(flow.name) have coming up?",
            line: "I'll keep it in your notes, so you can ask about it.",
            back: goBack
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                field
                if !isEmpty {
                    Text("When?").storyLine().accessibilityAddTraits(.isHeader)
                    StoryChips(
                        flow.days + [nil], title: dayTitle, isPicked: { !flow.news.isEmpty && $0 == flow.newsDay }
                    ) { day in
                        flow.tell(words, on: day)
                    }
                }
            }
        } foot: {
        }
    }

    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
            TextField("What is it?", text: $words, prompt: .storyPrompt("A trip, a new job…"))
                .submitLabel(.done).focused($isTyping).limited($words, to: Self.limit)
                .accessibilityLabel("What is it?")
            StoryLimit(text: words, limit: Self.limit)
        }
        .storyField(isFocused: isTyping)
    }

    private func dayTitle(_ day: String?) -> String {
        guard let day else { return "Later or not sure" }
        let word = StoryTime.word(for: day, today: flow.today)
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// Emptying the box takes back what you said.
    private func goBack() {
        if isEmpty { flow.forgetNews() }
        if let back = flow.back { flow.go(to: back) }
    }
}

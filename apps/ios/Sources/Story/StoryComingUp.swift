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

    private static let box = "box"

    var body: some View {
        ScrollViewReader { page in screen(page) }
    }

    private func screen(_ page: ScrollViewProxy) -> some View {
        StoryPage(
            title: "What does \(flow.name) have coming up?",
            line: "I'll keep it in your notes, so you can ask about it.",
            back: goBack
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                field.id(Self.box)
                    // With large text or a small iPhone, the end of what you type would be under the keyboard. To the
                    // top, because the page's bottom still counts from before the keyboard.
                    .onGeometryChange(for: Bool.self) { box in
                        box.bounds(of: .scrollView).map { $0.maxY < box.size.height } ?? false
                    } action: { isCut in
                        if isCut, isTyping { withAnimation { page.scrollTo(Self.box, anchor: .top) } }
                    }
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

    private func goBack() { flow.leaveNews(words) }

    private var field: some View {
        StoryTypeBox(
            title: "What is it?", prompt: "A trip, a new job…", text: $words, limit: Self.limit, typing: $isTyping
        ) { isTyping = false }
        .submitLabel(.done)
    }

    private func dayTitle(_ day: String?) -> String {
        guard let day else { return "Later or not sure" }
        let word = StoryTime.word(for: day, today: flow.today)
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}

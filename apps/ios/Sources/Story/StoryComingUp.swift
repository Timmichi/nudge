import NudgeUI
import SwiftUI

/// Screen 5: what your friend has coming up, and when. It only shapes the text; "I'm not sure" goes straight to it.
struct StoryComingUp: View {
    let flow: StoryFlow
    /// "Work or school" is open and none of its answers is picked yet.
    @State private var asksWhichWork = false
    @FocusState private var isTyping: Bool

    static let limit = TypedLimit(most: 60, counterFrom: 50)

    private enum Kind: Hashable {
        case news(StoryNews)
        case work

        static let all: [Kind] = [.news(.trip), .work, .news(.move), .news(.other), .news(.unsure)]

        var title: String {
            switch self {
            case .news(let news): news.title
            case .work: "Work or school"
            }
        }
    }

    private var picked: Kind? {
        guard let news = flow.news else { return asksWhichWork ? .work : nil }
        return StoryNews.work.contains(news) ? .work : .news(news)
    }

    var body: some View {
        @Bindable var flow = flow
        StoryPage(
            title: "What does \(flow.name) have coming up?", line: "It helps me write the text.",
            back: goBack, skip: flow.skipNews
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                StoryChips(Kind.all, title: \.title, isPicked: { $0 == picked }, pick: pick)
                if picked == .work {
                    StoryChips(StoryNews.work, title: \.title, isPicked: { $0 == flow.news }, pick: flow.tell)
                }
                if flow.news == .other { field }
                if let news = flow.news, news != .unsure {
                    Text("When?").storyLine().accessibilityAddTraits(.isHeader)
                    StoryChips(flow.days + [nil], title: dayTitle, isPicked: { _ in false }, pick: flow.pickDay)
                }
            }
        } foot: {
        }
    }

    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
            let words = Binding(get: { flow.typedNews }, set: flow.typeNews)
            TextField("What is it?", text: words, prompt: .storyPrompt("The wedding, a big show…"))
                .submitLabel(.done).focused($isTyping).limited(words, to: Self.limit)
                .accessibilityLabel("What is it?")
            StoryLimit(text: flow.typedNews, limit: Self.limit)
        }
        .storyField(isFocused: isTyping)
    }

    private func pick(_ kind: Kind) {
        switch kind {
        case .work:
            guard picked != .work else { return }
            asksWhichWork = true
            flow.tell(nil)
        case .news(let news):
            asksWhichWork = false
            flow.tell(news)
        }
    }

    private func dayTitle(_ day: String?) -> String {
        guard let day else { return "Later or not sure" }
        let word = StoryTime.word(for: day, today: flow.today)
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    private func goBack() {
        if let back = flow.back { flow.go(to: back) }
    }
}

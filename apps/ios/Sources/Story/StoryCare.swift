import NudgeUI
import SwiftUI

/// Screen 7: what you'd like with your friend, which suggests how often.
struct StoryCare: View {
    let flow: StoryFlow
    @State private var choosesHowOften = false

    var body: some View {
        StoryPage(
            title: "What would you like with \(flow.name)?",
            line: flow.reminder.map {
                "Your text is saved. I'll remind you \($0.words(today: flow.today))."
            } ?? "Pick any that fit.",
            back: goBack, skip: flow.skipCare
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                ForEach(Hope.care, id: \.self) { hope in
                    StoryRow(hope.withFriend, detail: hope.whatItMeans, isPicked: flow.care.contains(hope)) {
                        flow.toggleCare(hope)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NudgeSpace.s) { howOften }
                    VStack(alignment: .leading, spacing: 0) { howOften }
                }
            }
        } foot: {
            StoryButton("Next") { flow.go(to: .signIn) }
        }
        .nudgeSheet(isPresented: $choosesHowOften) {
            NudgeSheet(title: "How often?") {
                VStack(spacing: NudgeSpace.s) {
                    ForEach(StoryFlow.rhythms, id: \.self) { days in
                        ChoiceCard(Rhythm.words(days), selected: flow.rhythmDays == days) {
                            flow.pickRhythm(days)
                            choosesHowOften = false
                        }
                    }
                }
            } footer: {
                NudgeButton("Back", kind: .quiet) { choosesHowOften = false }
            }
        }
    }

    @ViewBuilder private var howOften: some View {
        Text(
            flow.rhythmDays.map { "A nudge about \(Rhythm.words($0).lowercased())" }
                ?? "No schedule until you've talked"
        )
        .storyLine()
        Button {
            choosesHowOften = true
        } label: {
            Text("Change").storyLine().underline().fixedSize().frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change how often")
    }

    private func goBack() {
        if let back = flow.back { flow.go(to: back) }
    }
}

extension Hope {
    fileprivate var withFriend: String {
        switch self {
        case .closer: "Get closer"
        case .steady: "Not drift apart"
        case .back: "Get back in touch"
        case .gentle: "Go gently"
        case .words, .other: title
        }
    }

    fileprivate var whatItMeans: String {
        switch self {
        case .closer: "More ideas, more often"
        case .steady: "A light hello now and then"
        case .back: "One easy step at a time"
        case .gentle: "Short texts, more space"
        case .words, .other: ""
        }
    }
}

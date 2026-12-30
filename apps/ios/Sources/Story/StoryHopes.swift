import NudgeUI
import SwiftUI

/// Screen 3: what you're hoping for.
struct StoryHopes: View {
    let flow: StoryFlow
    /// Nil in practice.
    let onAccount: (() -> Void)?

    var body: some View {
        StoryPage(
            title: "What are you hoping for?", line: "Pick as many as you like.",
            intro: flow.hasMet ? nil : "I'm Nudge. I help you stay close to your friends.",
            back: goBack, skip: goOn
        ) {
            StoryChips(Hope.allCases, title: \.title, isPicked: flow.hopes.contains, pick: flow.toggle)
        } foot: {
            StoryButton("Next") { flow.go(to: .help) }.disabled(flow.hopes.isEmpty)
            if let onAccount { StoryQuietButton("I already have an account", action: onAccount) }
        }
    }

    private func goBack() { flow.go(to: .arrival) }
    private func goOn() { flow.go(to: .friend) }
}

/// Nudge offers its help, once it knows what you want.
struct StoryHelp: View {
    let flow: StoryFlow

    var body: some View {
        VStack(spacing: 0) {
            StoryTop(back: { flow.go(to: .hopes) }, skip: { flow.go(to: .friend) })
            StoryCard(
                .speech(
                    .init(
                        name: flow.hopes == [.other] ? "Here's what I can do." : "I can help with that.",
                        "I'll tell you when it's a good time to reach out, and we'll figure out what to say together."))
            )
            .padding(.top, NudgeSpace.m).padding(.horizontal, NudgeSpace.xxl)
            Spacer()
            StoryButton("Let's start with one friend") { flow.go(to: .friend) }
                .padding(.vertical, NudgeSpace.s).padding(.horizontal, NudgeSpace.xxl)
        }
        // Any larger, a small iPhone cuts off what Nudge says.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

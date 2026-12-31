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
            VStack(spacing: NudgeSpace.s) {
                ForEach(Hope.allCases, id: \.self) { hope in
                    StoryRow(hope.title, end: .tick(flow.hopes.contains(hope))) { flow.toggle(hope) }
                }
            }
        } foot: {
            NudgeButton("Next") { flow.go(to: .help) }.disabled(flow.hopes.isEmpty)
            if let onAccount { NudgeButton("I already have an account", kind: .quiet, action: onAccount) }
        }
    }

    private func goBack() { flow.go(to: .arrival) }
    private func goOn() { flow.go(to: .friend) }
}

/// Nudge offers its help, once it knows what you want.
struct StoryHelp: View {
    let flow: StoryFlow

    var body: some View {
        StoryPage(
            title: flow.hopes == [.other] ? "Here's what I can do." : "I can help with that.",
            line: "I'll tell you when it's a good time to reach out, and help you think of what to say.",
            back: goBack, skip: goOn
        ) {
        } foot: {
            NudgeButton("Let's start with one friend", action: goOn)
        }
    }

    private func goBack() { flow.go(to: .hopes) }
    private func goOn() { flow.go(to: .friend) }
}

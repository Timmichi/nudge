import NudgeUI
import SwiftUI

/// What you're hoping for, asked once your first bubble is done.
struct StoryHopes: View {
    let flow: StoryFlow

    var body: some View {
        StoryPage(
            title: "What are you hoping for?", line: "Pick as many as you like.",
            back: flow.back.map { back in { flow.go(to: back) } }, skip: goOn
        ) {
            VStack(spacing: NudgeSpace.s) {
                ForEach(Hope.allCases, id: \.self) { hope in
                    StoryRow(hope.title, end: .tick(flow.hopes.contains(hope))) { flow.toggle(hope) }
                }
            }
        } foot: {
            NudgeButton("Next", action: goOn).disabled(flow.hopes.isEmpty)
        }
    }

    private func goOn() { flow.go(to: .care) }
}

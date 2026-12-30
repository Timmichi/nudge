import NudgeUI
import SwiftUI

/// Settings › Replay the setup: the same screens as practice (specs/019-first-setup, "Rules"). It saves nothing.
struct SetupReplay: View {
    let onEnd: () -> Void
    @State private var flow = StoryFlow(practice: true)

    var body: some View {
        StoryView(flow: flow, onEnd: { _ in onEnd() })
            .safeAreaInset(edge: .top, spacing: 0) { SetupPracticeBar(onClose: onEnd) }
    }
}

/// "Practice" above every screen, and the way out.
struct SetupPracticeBar: View {
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Text("Practice").storyHint().frame(maxWidth: .infinity)
                // The largest text would reach the button.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Chip(systemImage: "xmark", label: "Close", action: onClose)
        }
        .padding(.horizontal, NudgeSpace.page)
    }
}

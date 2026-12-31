import NudgeUI
import SwiftUI

/// Settings › Replay the setup: the same screens as practice (specs/019-first-setup, "Rules"). It saves nothing.
struct SetupReplay: View {
    let onEnd: () -> Void
    @State private var flow = StoryFlow(practice: true)

    var body: some View {
        StoryView(flow: flow, onEnd: { _ in onEnd() })
            .safeAreaInset(edge: .top, spacing: 0) {
                // Light like the setup under it, also in dark mode.
                SetupPracticeBar(onSky: !flow.step.isPainted, onClose: onEnd).environment(\.colorScheme, .light)
            }
    }
}

/// "Practice" above every screen, and the way out.
struct SetupPracticeBar: View {
    var close = "Close"
    /// Over the app's own sky, where the story's white words are too pale to read.
    var onSky = false
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Group {
                if onSky {
                    Text("Practice").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
                } else {
                    Text("Practice").storyHint()
                }
            }
            .frame(maxWidth: .infinity)
            // The largest text would reach the button.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Chip(systemImage: "xmark", label: close, action: onClose)
        }
        .padding(.horizontal, NudgeSpace.page)
    }
}

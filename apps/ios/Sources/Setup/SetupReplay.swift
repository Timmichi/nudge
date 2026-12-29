import NudgeUI
import SwiftUI

/// Settings › Replay the setup: the same screens as practice, over an account that already has things in it
/// (specs/019-first-setup, "Rules"). It saves nothing and only reads your flame and stars.
struct SetupReplay: View {
    let api: Client
    let onEnd: () -> Void
    @State private var flow = SetupFlow(practice: true)

    var body: some View {
        SetupView(flow: flow, onEnd: onEnd)
            .overlay(alignment: .top) { SetupPracticeBar(onClose: onEnd) }
            .task {
                if case .loaded(let board) = await TodayBoard.load(from: api) { flow.practise(with: board) }
            }
    }
}

/// "Practice" on every screen, and the way out, level with the setup's Back button.
struct SetupPracticeBar: View {
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Text("Practice").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.inkSoft)
                .frame(maxWidth: .infinity)
                // The largest text would reach the title below.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Chip(systemImage: "xmark", label: "Close", action: onClose)
        }
        .padding(.horizontal, NudgeSpace.page)
    }
}

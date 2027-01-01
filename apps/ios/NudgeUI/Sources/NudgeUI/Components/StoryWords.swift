import SwiftUI

@MainActor extension Text {
    /// The words at the top of a story screen.
    public func storyTitle() -> some View {
        font(NudgeFont.pageTitle).foregroundStyle(StoryColor.words).onPainting().accessibilityAddTraits(.isHeader)
    }

    /// A line under the title.
    public func storyLine() -> some View {
        font(NudgeFont.reply).foregroundStyle(StoryColor.wordsSoft).onPainting()
    }

    /// Small words to tap, or that say what to tap.
    public func storyHint() -> some View {
        font(NudgeFont.chip).foregroundStyle(StoryColor.words).onPainting()
    }
}

extension View {
    fileprivate func onPainting() -> some View { shadow(color: StoryColor.wordsShadow, radius: 7, y: 1) }
}

/// The gallery's and the snapshot's.
struct StoryWordsStates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Text("Nudge heard something, very far away.").storyTitle()
            Text("Pick as many as you like.").storyLine()
            Text("Tap the light").storyHint().frame(maxWidth: .infinity)
        }
        .padding(NudgeSpace.xl)
        .background(StoryColor.ink, in: .rect(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Story words") { StoryWordsStates().padding() }

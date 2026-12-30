import SwiftUI

/// The story's one main button: white on the painting, or violet once it's what you said to Nudge.
public struct StoryButton: View {
    let title: String
    let isSaid: Bool
    let action: () -> Void

    public init(_ title: String, isSaid: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isSaid = isSaid
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title).font(NudgeFont.rowTitle).multilineTextAlignment(.center)
                .foregroundStyle(isSaid ? StoryColor.yoursInk : StoryColor.ink)
                .padding(.vertical, NudgeSpace.s).padding(.horizontal, NudgeSpace.xl)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(isSaid ? StoryColor.yours : StoryColor.card, in: .rect(cornerRadius: 27))
        }
        .buttonStyle(Press())
        .allowsHitTesting(!isSaid)
    }

    private struct Press: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(NudgeMotion.settle, value: configuration.isPressed)
        }
    }
}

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
            StoryButton("What are you?") {}
            StoryButton("What are you?", isSaid: true) {}
            StoryButton("Next") {}.disabled(true)
            Text("Tap the light").storyHint().frame(maxWidth: .infinity)
        }
        .padding(NudgeSpace.xl)
        .background(StoryColor.ink, in: .rect(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Story words and buttons") { StoryWordsStates().padding() }

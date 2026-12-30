import NudgeUI
import SwiftUI

/// One screen of the story with something to answer (specs/019-first-setup): Back and Skip at the top, the words, the
/// answers, and the buttons at the bottom. It scrolls when it doesn't all fit.
struct StoryPage<Content: View, Foot: View>: View {
    let title: String
    var line: String?
    /// Nudge says who it is, when you skipped meeting it.
    var intro: String?
    var back: (() -> Void)?
    var skip: (() -> Void)?
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    /// A double tap's second tap would land on this screen's buttons, so they wait a moment.
    @State private var takesTaps = false
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 0) {
            StoryTop(back: back, skip: skip)
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    if let intro {
                        Text(intro).font(NudgeFont.rowTitle).foregroundStyle(StoryColor.ink)
                            .padding(.vertical, NudgeSpace.m).padding(.horizontal, NudgeSpace.l)
                            .background(StoryColor.card, in: .rect(cornerRadius: 20))
                            .padding(.bottom, NudgeSpace.s)
                    }
                    Text(title).storyTitle().accessibilityFocused($onTitle)
                        // Any larger, a small iPhone breaks "remembered" in two.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    if let line { Text(line).storyLine() }
                    content.padding(.top, NudgeSpace.m)
                    // Pinned, the largest text's buttons would cover the answers.
                    if textSize.isAccessibilitySize { buttons }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, NudgeSpace.m)
                .padding(.horizontal, NudgeSpace.xxl)
                .background {
                    GeometryReader { answers in
                        Color.clear.preference(key: StoryAnswersEnd.self, value: answers.frame(in: .global).maxY)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            if !textSize.isAccessibilitySize { buttons.padding(.horizontal, NudgeSpace.xxl) }
        }
        .allowsHitTesting(takesTaps)
        .task {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            takesTaps = true
            onTitle = true
        }
    }

    private var buttons: some View {
        VStack(spacing: NudgeSpace.xs) { foot }.padding(.vertical, NudgeSpace.s)
    }
}

/// Back on the left and Skip on the right, each only where there is one.
struct StoryTop: View {
    var back: (() -> Void)?
    var skip: (() -> Void)?

    var body: some View {
        HStack {
            if let back { button("Back", back) }
            Spacer()
            if let skip { button("Skip", skip) }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, NudgeSpace.xxl).padding(.top, NudgeSpace.s)
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).storyHint().frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
            .buttonStyle(.plain)
    }
}

/// Where a page's answers end on screen, from its top.
struct StoryAnswersEnd: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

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
    @Environment(\.storyAnswersEnd) private var answersEnd

    var body: some View {
        VStack(spacing: 0) {
            StoryTop(back: back, skip: skip)
            ScrollViewReader { page in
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
                        content.padding(.top, NudgeSpace.m).environment(\.storyScroll, page)
                        // Pinned, the largest text's buttons would cover the answers.
                        if textSize.isAccessibilitySize { buttons }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, NudgeSpace.m)
                    .padding(.horizontal, NudgeSpace.xxl)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .global).maxY
                    } action: {
                        answersEnd.wrappedValue = $0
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
            if let back {
                button(back) {
                    // Its circle doesn't grow with the text.
                    Image(systemName: "chevron.left").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
            }
            Spacer()
            if let skip { button(skip) { Text("Skip").padding(.horizontal, NudgeSpace.l).frame(minHeight: 44) } }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, NudgeSpace.xxl).padding(.top, NudgeSpace.s)
    }

    private func button(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label().font(NudgeFont.chip).foregroundStyle(StoryColor.words)
                .storyGlass(in: .rect(cornerRadius: 22)).contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}

extension EnvironmentValues {
    /// Where a page's answers end on screen, from its top.
    @Entry var storyAnswersEnd: Binding<CGFloat?> = .constant(nil)
    /// Scrolls the page a box is on.
    @Entry var storyScroll: ScrollViewProxy?
    /// Set true once Nudge has landed, for the setup tester's own greeting in place of the talk. Nil in the real setup.
    @Entry var storyLanded: Binding<Bool>?
}

/// Something to type on the story's glass. It grows down as the words wrap, so you always see all you wrote, and
/// Return moves on instead of adding a line.
struct StoryTypeBox: View {
    let title: String
    var prompt: String?
    @Binding var text: String
    let limit: TypedLimit
    let typing: FocusState<Bool>.Binding
    let onReturn: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.storyScroll) private var page

    private struct Place: Equatable {
        let height: CGFloat
        let page: CGFloat
        let isCut: Bool
    }

    var body: some View {
        // The largest text needs the whole width, so the count goes under it.
        let layout =
            textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: NudgeSpace.xs))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: NudgeSpace.xs))
        layout {
            TextField(title, text: $text, prompt: .storyPrompt(prompt ?? title), axis: .vertical)
                // A small iPhone with the largest text shows five lines above the keyboard; a sixth scrolls to your place.
                .lineLimit(1...5).focused(typing).accessibilityLabel(title)
                .onChange(of: text, initial: true) { old, typed in
                    let returned = ReminderTextField.returned(old: old, typed: typed)
                    // Return's own line break goes; a pasted one becomes a space.
                    let line =
                        returned
                        ? typed.filter { !$0.isNewline } : String(typed.map { $0.isNewline ? " " : $0 })
                    let kept = limit.fitted(line, from: old)
                    if kept != typed { text = kept }
                    if returned { onReturn() }
                }
            StoryLimit(text: text, limit: limit)
        }
        .storyField(isFocused: typing.wrappedValue)
        .id(title)
        // With large text or a small iPhone, the end of what you type would be under the keyboard. Only when the box
        // grows or the keyboard opens, so you can still drag the page. To the top, because the page's bottom still
        // counts from before the keyboard.
        .onGeometryChange(for: Place.self) { box in
            let seen = box.bounds(of: .scrollView)
            return Place(
                height: box.size.height, page: seen?.height ?? 0, isCut: (seen?.maxY ?? .infinity) < box.size.height)
        } action: { old, new in
            guard new.isCut, typing.wrappedValue, old.height != new.height || old.page != new.page else { return }
            withAnimation { page?.scrollTo(title, anchor: .top) }
        }
    }
}

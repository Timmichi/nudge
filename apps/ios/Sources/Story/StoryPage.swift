import NudgeUI
import SwiftUI

/// One screen of the setup with something to answer (specs/019-first-setup): Back and Skip at the top, Nudge in the sky,
/// then the words, the answers, and the buttons at the bottom. It scrolls when it doesn't all fit.
struct StoryPage<Content: View, Foot: View>: View {
    let title: String
    var line: String?
    /// What Nudge says first, above the title.
    var intro: String?
    var back: (() -> Void)?
    var skip: (() -> Void)?
    /// The last screen: Nudge is big and the words are lower.
    var isGoodbye = false
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    /// A double tap's second tap would land on this screen's buttons, so they wait a moment.
    @State private var takesTaps = false
    @State private var hasArrived = false
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.storyIsTight) private var isTight

    var body: some View {
        GeometryReader { screen in
            VStack(spacing: 0) {
                Color.clear.frame(height: sky(in: screen))
                ScrollViewReader { page in
                    ScrollView {
                        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                            if let intro {
                                Text(intro).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                            }
                            Text(title).font(isGoodbye ? NudgeFont.pageTitle : NudgeFont.pageName)
                                .foregroundStyle(NudgeColor.ink).accessibilityAddTraits(.isHeader)
                                .accessibilityFocused($onTitle)
                                .contentTransition(.opacity).animation(.default, value: title)
                            if let line { Text(line).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft) }
                            content.padding(.top, NudgeSpace.m).environment(\.storyScroll, page)
                                .modifier(StoryArrives(hasArrived: hasArrived, order: 1))
                            // Pinned, the largest text's buttons would cover the answers.
                            if textSize.isAccessibilitySize { buttons }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, NudgeSpace.l).padding(.bottom, NudgeSpace.s)
                        .padding(.horizontal, NudgeSpace.xxl)
                        // Any larger, a small iPhone breaks "remembered" and "reaching" in two.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                if !textSize.isAccessibilitySize { buttons.padding(.horizontal, NudgeSpace.xxl) }
            }
        }
        .overlay(alignment: .top) { StoryTop(back: back, skip: skip) }
        .allowsHitTesting(takesTaps)
        .onAppear { hasArrived = true }
        .task {
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            takesTaps = true
            onTitle = true
        }
    }

    /// The room above the words for Nudge and the buttons at the top.
    private func sky(in screen: GeometryProxy) -> CGFloat {
        if isTight { return 66 }
        let whole = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
        let feet = StoryPlace.nudge(isGoodbye ? .goodbye : .hopes, isTight: false).y
        return max(66, whole * feet + 4 - screen.safeAreaInsets.top)
    }

    private var buttons: some View {
        VStack(spacing: NudgeSpace.xs) { foot }.padding(.vertical, NudgeSpace.s)
            .modifier(StoryArrives(hasArrived: hasArrived, order: 3))
    }
}

/// The answers come up a moment after the words. With Reduce Motion they fade in where they are.
private struct StoryArrives: ViewModifier {
    let hasArrived: Bool
    let order: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.opacity(hasArrived ? 1 : 0).offset(y: hasArrived || reduceMotion ? 0 : 18)
            .animation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.12 + order * 0.05), value: hasArrived)
    }
}

/// Back on the left and Skip on the right, each only where there is one.
struct StoryTop: View {
    var back: (() -> Void)?
    var skip: (() -> Void)?

    var body: some View {
        HStack {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44).nudgeChromeGlass(in: .circle, onSoftPage: false)
                        .contentShape(.circle)
                }
                .accessibilityLabel("Back")
            }
            Spacer()
            if let skip {
                Button(action: skip) {
                    Text("Skip").padding(.horizontal, NudgeSpace.l).frame(minHeight: 44)
                        .nudgeChromeGlass(in: .capsule, onSoftPage: false).contentShape(.capsule)
                }
            }
        }
        .font(NudgeFont.chip).foregroundStyle(NudgeColor.ink).buttonStyle(.plain)
        // Any larger, Skip covers the light and Back's arrow its circle.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minHeight: 44)
        .padding(.horizontal, NudgeSpace.xxl).padding(.top, NudgeSpace.s)
    }
}

extension EnvironmentValues {
    /// Scrolls the page a box is on.
    @Entry var storyScroll: ScrollViewProxy?
}

/// Something to type on the setup's white card. It grows down as the words wrap, so you always see all you wrote, and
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

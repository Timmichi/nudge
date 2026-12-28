import NudgeUI
import SwiftUI

/// One screen of the first setup (specs/019-first-setup): words on top, a picture that takes the room left, and up to
/// two buttons. Words and buttons keep their places from one screen to the next, so nothing jumps.
struct SetupPage<Picture: View>: View {
    let title: String
    let line: String
    var main: SetupChoice?
    var quiet: SetupChoice?
    @ViewBuilder let picture: Picture
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: NudgeSpace.l) {
                    words
                    picture.frame(
                        maxWidth: .infinity, minHeight: textSize.isAccessibilitySize ? 440 : 280, maxHeight: .infinity)
                    // Pinned, the largest text's buttons would cover the picture.
                    if textSize.isAccessibilitySize { buttons }
                }
                .padding(.top, NudgeSpace.xxl * 2)
                // The whole screen when it all fits; it scrolls at the largest text sizes.
                .frame(minHeight: screen.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize { buttons }
        }
        .nudgeSky()
        // A new screen: VoiceOver starts at its title.
        .onChange(of: title) { onTitle = true }
    }

    private var buttons: some View {
        VStack(spacing: NudgeSpace.xs) {
            button(main, .main)
            button(quiet, .quiet)
        }
        .padding(.horizontal, NudgeSpace.xxl)
    }

    private var words: some View {
        VStack(spacing: NudgeSpace.s) {
            Text(title).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($onTitle)
            // Narrower than the screen, so the last word isn't left alone on a line.
            Text(line).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: 330)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .id(title)
        .transition(.swapped)
        // Room for two lines of each, so a shorter screen's picture stays where it was.
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .top)
        .padding(.horizontal, NudgeSpace.xxl)
    }

    /// A button that isn't on this screen still keeps its room.
    @ViewBuilder private func button(_ choice: SetupChoice?, _ kind: NudgeButton.Kind) -> some View {
        if let choice {
            NudgeButton(choice.title, kind: kind, action: choice.action)
        } else {
            NudgeButton(" ", kind: kind) {}.hidden()
        }
    }
}

/// A button under a setup screen.
struct SetupChoice {
    let title: String
    let action: () -> Void
}

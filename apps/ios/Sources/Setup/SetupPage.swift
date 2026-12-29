import NudgeUI
import SwiftUI

/// The setup's own sizes and waits; spacing, colours and type come from NudgeUI.
private enum SetupLook {
    /// The least room the picture gets, and at the largest text sizes, where the page scrolls.
    static let picture = 280.0, pictureAtLargestText = 440.0
    /// Narrower than the screen, so the last word isn't left alone on a line.
    static let lineWidth = 330.0
    /// Room for two lines of title and two under it, so a shorter screen's picture stays where it was.
    static let words = 140.0
    /// Seconds before a new screen takes a tap. A double tap's second tap lands on its button, in the same place.
    static let tapWait = 0.4
}

/// One screen of the first setup (specs/019-first-setup): words on top, a picture that takes the room left, and the
/// buttons. Words and buttons keep their places from one screen to the next, so nothing jumps.
struct SetupPage<Picture: View>: View {
    let title: String
    let line: String
    var main: SetupChoice?
    /// Sign in with Apple, where the main button is.
    var apple: AppleSignInButton?
    var quiet: SetupChoice?
    /// One more link, under the quiet one.
    var last: SetupChoice?
    /// Goes one screen back; nil shows no way back.
    var back: (() -> Void)?
    @ViewBuilder let picture: Picture
    /// When this screen came up.
    @State private var shownAt = Date.now
    /// What's in the picture takes taps, like the buttons after `tapWait`.
    @State private var takesTaps = false
    @State private var scroll = ScrollPosition()
    @AccessibilityFocusState private var onTitle: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: NudgeSpace.l) {
                    words
                    picture.frame(
                        maxWidth: .infinity,
                        minHeight: textSize.isAccessibilitySize ? SetupLook.pictureAtLargestText : SetupLook.picture,
                        maxHeight: .infinity
                    )
                    .allowsHitTesting(takesTaps)
                    // Pinned, the largest text's buttons would cover the picture.
                    if textSize.isAccessibilitySize { buttons }
                }
                .padding(.top, NudgeSpace.xxl * 2)
                // The whole screen when it all fits; it scrolls at the largest text sizes.
                .frame(minHeight: screen.size.height)
            }
            .scrollPosition($scroll)
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize { buttons }
        }
        .overlay(alignment: .topLeading) {
            if let back {
                Chip(systemImage: "chevron.left", label: "Back") { tapped(back) }.padding(.leading, NudgeSpace.page)
            }
        }
        .nudgeSky()
        // A new screen: it starts at its title, for VoiceOver too.
        .onChange(of: title) {
            scroll.scrollTo(edge: .top)
            shownAt = .now
        }
        .task(id: title) {
            takesTaps = false
            guard (try? await Task.sleep(for: .seconds(SetupLook.tapWait))) != nil else { return }
            takesTaps = true
            onTitle = true
        }
    }

    private var buttons: some View {
        VStack(spacing: NudgeSpace.xs) {
            if let apple { apple } else { button(main, .main) }
            button(quiet, .quiet)
            if let last { button(last, .quiet) }
        }
        .padding(.horizontal, NudgeSpace.xxl)
    }

    private var words: some View {
        VStack(spacing: NudgeSpace.s) {
            Text(title).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($onTitle)
            Text(line).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: SetupLook.lineWidth)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .id(title)
        .transition(.swapped)
        .frame(maxWidth: .infinity, minHeight: SetupLook.words, alignment: .top)
        .padding(.horizontal, NudgeSpace.xxl)
    }

    private func tapped(_ action: () -> Void) {
        if Date.now.timeIntervalSince(shownAt) > SetupLook.tapWait { action() }
    }

    /// A button that isn't on this screen still keeps its room.
    @ViewBuilder private func button(_ choice: SetupChoice?, _ kind: NudgeButton.Kind) -> some View {
        if let choice {
            NudgeButton(choice.title, kind: kind) { tapped(choice.action) }.disabled(choice.isOff)
        } else {
            NudgeButton(" ", kind: kind) {}.hidden()
        }
    }
}

/// A button under a setup screen.
struct SetupChoice {
    let title: String
    /// Dimmed until there's something to go on with.
    var isOff = false
    let action: () -> Void
}

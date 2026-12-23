import SwiftUI

/// The one-time question before Nudge's AI reads anything of yours (spec 010, decision 8, and its "Consent sheet"
/// words): shown the first time you send something to Nudge, when the server answers `no_consent`. Allow lets the
/// message through; Not now keeps everything working by hand. No frame on the board: proposed in its PR.
public struct AgentConsentSheet: View {
    let allowing: Bool
    let allow: () -> Void
    let notNow: () -> Void

    /// The spec's words (approved 2026-12-14, what Allow covers 2026-12-16), with talking and sorting your notes added
    /// for talk first and spec 015 (2026-12-20).
    public static let message =
        "Nudge uses AI from Anthropic (Claude) to talk with you about your friends and plans, turn what you say into "
        + "cards, suggest ideas and texts, sort your notes by who they're about, and each night to suggest nudges for "
        + "your friends. For that we send Anthropic your words, your friends' first names, your notes, and your recent "
        + "plans with them (what, when, and how they went). Anthropic doesn't train on it and deletes it within 30 "
        + "days, unless its safety systems flag it, which it may keep longer."

    /// - Parameter allowing: Allow is on its way to the server: its spinner shows.
    public init(allowing: Bool = false, allow: @escaping () -> Void, notNow: @escaping () -> Void) {
        self.allowing = allowing
        self.allow = allow
        self.notNow = notNow
    }

    /// Which words `message` is (spec 010, "Fixed words"): 1 before talk first, 2 since. Raise it by one with any change
    /// to `message`. Allow sends it, so the server knows which words you agreed to and asks again when they change.
    public static let version = 2

    public var body: some View {
        NudgeSheet(title: "Let Nudge use AI?", message: Self.message) {
            NudgeButton("Allow", systemImage: "checkmark", isLoading: allowing, action: allow)
            NudgeButton("Not now", kind: .quiet, action: notNow).disabled(allowing)
        }
        // Answered with Allow or Not now, never swiped away: a swipe would leave the waiting words neither sent nor
        // saved as a note (from /code-review).
        .interactiveDismissDisabled()
    }
}

/// Nudge's crisis screen (spec 010, decision 5, and its "Crisis screen" words): full screen and quiet, shown in place
/// of any answer when a message mentions suicide or self-harm, about you or a friend. No agent line, no card, one
/// button. 988 and 911 can be tapped to call. No frame on the board: proposed in its PR.
public struct CrisisScreen: View {
    let close: () -> Void

    public init(close: @escaping () -> Void) { self.close = close }

    /// The spec's words, with the numbers in bold and tappable.
    static let words: AttributedString = {
        let markdown =
            "If you or someone you know is thinking about suicide or self-harm, you're not alone.\n\n"
            + "In the US, call or text **[988](tel:988)** (Suicide & Crisis Lifeline). If someone is in danger right "
            + "now, call **[911](tel:911)**.\n\nIf it's a friend, reach out to them now."
        return
            (try? AttributedString(
                markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
    }()

    public var body: some View {
        // With the largest text the words scroll, and Close stays at the bottom.
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            ViewThatFits(in: .vertical) {
                words.frame(maxHeight: .infinity, alignment: .center)
                ScrollView { words }.dissolvingEdges()
            }
            NudgeButton("Close", kind: .soft, action: close)
        }
        .padding(.horizontal, NudgeSheetSpace.side).padding(.vertical, NudgeSpace.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(NudgeColor.background.ignoresSafeArea())
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            Image(systemName: "heart").font(.system(size: 30, weight: .regular)).foregroundStyle(NudgeColor.inkSoft)
                .accessibilityHidden(true)
            Text(Self.words).font(NudgeFont.body(19, .regular, relativeTo: .title3)).foregroundStyle(NudgeColor.ink)
                .tint(NudgeColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Consent sheet") {
    @Previewable @State var shown = true
    NudgeColor.sky.ignoresSafeArea()
        .nudgeSheet(isPresented: $shown) { AgentConsentSheet(allow: {}, notNow: {}) }
}

#Preview("Crisis screen") { CrisisScreen {} }

#Preview("Crisis screen, dark") { CrisisScreen {}.preferredColorScheme(.dark) }

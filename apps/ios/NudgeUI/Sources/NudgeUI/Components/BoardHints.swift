import SwiftUI

/// What shows on the one line under Today's bubbles (spec F3), centred above the reminders tray, one at a time: the
/// one-time hint, as in the motion prototype, or the pill about scrolling ("6 more ›", then "↺ Back to start").

/// Five or more bubbles: one glass pill, centred under them above the reminders tray. At the start it reads "6 more ›",
/// its arrow drifting right and back; once you've scrolled it turns into "↺ Back to start" in the same spot, and tapping
/// it goes back. Until someone has scrolled once (`teasing`), every few seconds its glass stretches to read "Swipe to
/// see 6 more" and shrinks back.
public struct StripPill: View {
    let count: Int
    let scrolled: Bool
    let teasing: Bool
    let backToStart: () -> Void
    @State private var stretched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown

    public init(count: Int, scrolled: Bool, teasing: Bool, backToStart: @escaping () -> Void) {
        self.count = count
        self.scrolled = scrolled
        self.teasing = teasing
        self.backToStart = backToStart
    }

    public var body: some View {
        Button(action: backToStart) {
            HStack(spacing: 5) {
                if scrolled {
                    Image(systemName: "arrow.counterclockwise").font(NudgeFont.pillDetail.weight(.bold))
                        .transition(swap)
                } else if stretched {
                    Image(systemName: "hand.draw").font(NudgeFont.pillDetail.weight(.bold)).transition(swap)
                }
                Text(words).font(NudgeFont.pill).contentTransition(reduceMotion ? .opacity : .interpolate)
                if !scrolled {
                    Image(systemName: "chevron.right").font(NudgeFont.caption.weight(.heavy))
                        .phaseAnimator(reduceMotion || !shown ? [false] : [false, true]) { arrow, out in
                            arrow.offset(x: out ? 4 : -1).opacity(out ? 0.5 : 1)
                        } animation: { _ in
                            .easeInOut(duration: 0.7)
                        }
                        .transition(swap)
                }
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, stretched && !scrolled ? NudgeSpace.l : NudgeSpace.m)
            .padding(.vertical, NudgeSpace.xs)
            .frame(minHeight: stretched && !scrolled ? StripPill.height : StripPill.height - 4)
            .nudgeGlass(.chip, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // "6 more" is only a sign (swipe the bubbles); only "Back to start" is a button.
        .allowsHitTesting(scrolled)
        .animation(reduceMotion ? NudgeMotion.settle : .spring(response: 0.4, dampingFraction: 0.8), value: scrolled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            scrolled ? "Back to the first bubbles" : "\(count) more bubbles. Swipe sideways to see them."
        )
        .accessibilityAddTraits(scrolled ? .isButton : .isStaticText)
        .task(id: teasing && !scrolled && !reduceMotion && shown) {
            stretched = false
            // Grows into words every few seconds (a glass stretch), then settles back.
            while !Task.isCancelled && teasing && !scrolled && !reduceMotion && shown {
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { stretched = true }
                try? await Task.sleep(for: .seconds(2.4))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { stretched = false }
                try? await Task.sleep(for: .seconds(2.4))
            }
        }
    }

    /// Its parts blur into each other as it changes; with Reduce Motion they only fade.
    private var swap: AnyTransition { reduceMotion ? .opacity : AnyTransition(.blurReplace) }

    private var words: String {
        if scrolled { return "Back to start" }
        return stretched ? "Swipe to see \(count) more" : "\(count) more"
    }

    /// The pill's tallest (stretched) before larger text; the board keeps this much room for it.
    public static let height: CGFloat = 34
}

/// A one-time hint: quiet grey words with an icon, breathing slowly, not a pill ("Hold a bubble, then drag it to an
/// action"), as in the motion prototype.
public struct HintLine: View {
    let systemImage: String
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(systemImage: String, text: String) {
        self.systemImage = systemImage
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).accessibilityHidden(true)
            Text(text)
        }
        .font(NudgeFont.buttonQuiet)
        .foregroundStyle(NudgeColor.inkSoft)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .phaseAnimator(reduceMotion ? [false] : [false, true]) { line, dim in
            line.opacity(dim ? 0.45 : 0.9)
        } animation: { _ in
            .easeInOut(duration: 1.8)
        }
        .allowsHitTesting(false)
    }
}

#Preview("Board hints") {
    VStack(spacing: 24) {
        StripPill(count: 2, scrolled: false, teasing: false, backToStart: {})
        StripPill(count: 2, scrolled: false, teasing: true, backToStart: {})
        StripPill(count: 2, scrolled: true, teasing: false, backToStart: {})
        HintLine(systemImage: "hand.tap", text: "Hold a bubble, then drag it to an action")
    }
    .padding(40)
    .background(NudgeColor.sky)
}

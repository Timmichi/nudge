import SwiftUI

/// Back to the newest in the chat (spec 010, "Back to the newest"; Tim, 2026-12-17, moved 2026-12-20): a round glass ⌄
/// at the right end of the ＋ chips row, once you've scrolled up more than about a screen, with a count when messages
/// came while you were up there. It keeps its place in the row while hidden, so showing it moves nothing and it covers
/// nothing; it fades both ways.
public struct LatestPill: View {
    let shown: Bool
    let newCount: Int
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - shown: scrolled up far enough; false fades it out.
    ///   - newCount: messages that came while scrolled up; 0 says "Latest".
    ///   - action: scroll to the bottom.
    public init(shown: Bool, newCount: Int, action: @escaping () -> Void) {
        self.shown = shown
        self.newCount = newCount
        self.action = action
    }

    /// The chips' height, so the row keeps its height with it in.
    static let size: CGFloat = 36

    public var body: some View {
        // Not drawn at all while hidden: glass at no opacity can still show its rim (from /code-review).
        ZStack {
            if shown {
                button.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .frame(width: Self.size, height: Self.size)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: shown)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: newCount)
    }

    private var button: some View {
        Button(action: action) {
            Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(NudgeColor.ink)
                .frame(width: Self.size, height: Self.size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: true)
        .overlay(alignment: .topTrailing) {
            if newCount > 0 {
                Text("\(newCount)").font(NudgeFont.body(11, .heavy, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.onFill).monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                    .background(NudgeColor.toast, in: Capsule())
                    .offset(x: 5, y: -5)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(newCount > 0 ? "\(newCount) new, go to the newest" : "Go to the newest")
    }
}

/// The ＋ chips with the button hidden, shown, and with "2", for previews, the gallery and the snapshot tests. At the
/// chat's width (its bottom is inset 8, not the sheet's side), where the three chips and the button share one row on a
/// 6.3-inch or bigger phone.
public struct LatestPillStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            // Hidden: it keeps its place and draws nothing.
            MakeChips(
                onSoftPage: true, latest: LatestPill(shown: false, newCount: 0) {}, onPromise: {}, onReminder: {},
                onNote: {})
            MakeChips(
                onSoftPage: true, latest: LatestPill(shown: true, newCount: 0) {}, onPromise: {}, onReminder: {},
                onNote: {})
            MakeChips(
                onSoftPage: true, latest: LatestPill(shown: true, newCount: 2) {}, onPromise: {}, onReminder: {},
                onNote: {})
        }
        .padding(.horizontal, NudgeChrome.keyboardInset - NudgeSheetSpace.side)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Latest pill: hidden, Latest, 2 new") {
    LatestPillStates().padding().nudgeSoftPage()
}

#Preview("Latest pill, dark") {
    LatestPillStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}

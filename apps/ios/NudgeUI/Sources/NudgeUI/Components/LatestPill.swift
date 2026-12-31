import SwiftUI

/// Back to the newest in the chat (spec 010, "Back to the newest"; Tim, 2026-12-17, moved 2026-12-20): a round glass ⌄
/// over the right end of the box, once you've scrolled up more than about a screen, with a count when messages came
/// while you were up there. It keeps its place while hidden, so showing it moves nothing, and it sits where the chat's
/// words have almost faded; it fades both ways.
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

/// The button hidden, shown, and with "2", for previews, the gallery and the snapshot tests.
public struct LatestPillStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .trailing, spacing: NudgeSpace.l) {
            // Hidden: it keeps its place and draws nothing.
            LatestPill(shown: false, newCount: 0) {}
            LatestPill(shown: true, newCount: 0) {}
            LatestPill(shown: true, newCount: 2) {}
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

#Preview("Latest pill: hidden, Latest, 2 new") {
    LatestPillStates().padding().nudgeSoftPage()
}

#Preview("Latest pill, dark") {
    LatestPillStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}

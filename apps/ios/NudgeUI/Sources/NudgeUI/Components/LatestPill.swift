import SwiftUI

/// Back to the newest in the chat (spec 010, "Back to the newest"; Tim, 2026-12-17): a glass pill, centred above the box
/// and its chips, once you've scrolled up more than about a screen. "Latest ⌄", or "2 new ⌄" when messages came while you
/// were up there. It floats over the chat, so showing and hiding it moves nothing; it fades both ways.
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

    /// "Latest", "1 new", "2 new".
    static func words(_ newCount: Int) -> String { newCount > 0 ? "\(newCount) new" : "Latest" }

    public var body: some View {
        // Not drawn at all while hidden: glass at no opacity can still show its rim (from /code-review).
        ZStack {
            if shown {
                pill.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: shown)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: newCount)
    }

    private var pill: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(Self.words(newCount)).font(NudgeFont.body(15, .medium, relativeTo: .subheadline))
                    .contentTransition(.numericText())
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, 14).padding(.vertical, 6)
            // The chips' height: 36 at the usual text size.
            .frame(minHeight: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: true)
        .accessibilityLabel(newCount > 0 ? "\(newCount) new, go to the newest" : "Go to the newest")
    }
}

/// The pill hidden, "Latest" and "2 new", for previews, the gallery and the snapshot tests.
public struct LatestPillStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            // Hidden: it keeps its place and draws nothing.
            LatestPill(shown: false, newCount: 0) {}
            LatestPill(shown: true, newCount: 0) {}
            LatestPill(shown: true, newCount: 2) {}
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Latest pill: hidden, Latest, 2 new") {
    LatestPillStates().padding().nudgeSoftPage()
}

#Preview("Latest pill, dark") {
    LatestPillStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}

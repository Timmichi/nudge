import SwiftUI

/// The box while you talk to Nudge (spec 010, "Speaking", decided 2026-12-14): ✕ to throw it away, a waveform of your
/// voice, the time so far, and ✓ to finish. No words show while you talk; they come after ✓. Tap to start and ✓ to
/// finish, never hold. It stops by itself at 2:00, never on a pause. It takes the box's place on the keyboard, in the
/// same glass and height.
public struct ListeningBar: View {
    let levels: [CGFloat]
    let elapsed: Duration
    let onSoftPage: Bool
    let cancel: () -> Void
    let finish: () -> Void
    /// The reader's text size, as the box's words grow with it.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    /// The most you can talk (spec 010, decision 9).
    public static let longest: Duration = .seconds(120)
    /// How many bars the waveform draws: the newest on the right.
    public static let bars = 28

    /// - Parameters:
    ///   - levels: how loud you've been lately, each 0 to 1, oldest first; the newest `bars` show.
    ///   - elapsed: how long you've talked.
    ///   - onSoftPage: on a list's soft page, as the box it replaces.
    ///   - cancel: ✕: throw the recording away.
    ///   - finish: ✓: stop and put your words in the box.
    public init(
        levels: [CGFloat], elapsed: Duration, onSoftPage: Bool = false, cancel: @escaping () -> Void,
        finish: @escaping () -> Void
    ) {
        self.levels = levels
        self.elapsed = elapsed
        self.onSoftPage = onSoftPage
        self.cancel = cancel
        self.finish = finish
    }

    /// "0:42", and "1:52 · 8 sec left" in the last 10 seconds.
    static func clock(_ elapsed: Duration) -> String {
        let seconds = max(0, Int(elapsed.components.seconds))
        let shown = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
        let left = Int(longest.components.seconds) - seconds
        return left <= 10 ? "\(shown) · \(max(0, left)) sec left" : shown
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.m) {
            Button(action: cancel) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 36, height: 36).background(NudgeColor.field, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Throw it away")
            // Quiet dots until there's sound; on a narrow screen the oldest bars give way to the time.
            let recent = Array(levels.suffix(Self.bars))
            Waveform(levels: Array(repeating: 0, count: Self.bars - recent.count) + recent)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing).frame(height: 32).clipped()
            Text(Self.clock(elapsed)).font(NudgeFont.body(15, .semibold, relativeTo: .body)).monospacedDigit()
                .foregroundStyle(NudgeColor.inkSoft).fixedSize()
                .accessibilityLabel("Talking for \(Self.clock(elapsed))")
            Button(action: finish) {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(NudgeColor.onFill)
                    .frame(width: 36, height: 36).background(NudgeColor.maroonFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done talking")
        }
        .padding(.horizontal, NudgeSpace.s).frame(minHeight: ActionBox.emptyHeight(textScale))
        .nudgeChromeGlass(in: RoundedRectangle(cornerRadius: 25), onSoftPage: onSoftPage, interactive: false)
    }
}

/// Bars as tall as each level, the newest nearest ✓; a dot where there's no sound yet.
private struct Waveform: View {
    let levels: [CGFloat]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule().fill(NudgeColor.maroon).frame(width: 3, height: 3 + 29 * min(1, max(0, level)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The listening bar's states, for previews, the gallery and the snapshot tests.
public struct ListeningBarStates: View {
    public init() {}

    /// A made-up voice: louder and quieter in turn.
    private static let talking: [CGFloat] = (0..<40).map { index in
        let wave: CGFloat = abs(sin(CGFloat(index) * 0.7))
        let beat = CGFloat(index % 3 + 1) / 3
        return 0.15 + 0.8 * wave * beat
    }

    public var body: some View {
        let talking = Self.talking
        return VStack(spacing: NudgeSpace.l) {
            ListeningBar(levels: [], elapsed: .zero, cancel: {}, finish: {})
            ListeningBar(levels: talking, elapsed: .seconds(42), cancel: {}, finish: {})
            ListeningBar(levels: talking, elapsed: .seconds(112), onSoftPage: true, cancel: {}, finish: {})
        }
    }
}

#Preview("Listening bar") {
    ListeningBarStates().padding(NudgeSpace.page).frame(maxHeight: .infinity).nudgeSky()
}

#Preview("Listening bar, dark") {
    ListeningBarStates().padding(NudgeSpace.page).frame(maxHeight: .infinity).nudgeSky()
        .preferredColorScheme(.dark)
}

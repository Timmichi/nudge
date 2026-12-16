import SwiftUI

/// Nudge's own small mark, for now the sparkle (its own logo is still to be designed, Tim 2026-12-14).
public struct NudgeMark: View {
    let size: CGFloat

    public init(size: CGFloat = 18) { self.size = size }

    public var body: some View {
        Image(systemName: "sparkle").font(.system(size: size, weight: .semibold)).foregroundStyle(NudgeColor.maroon)
            .accessibilityHidden(true)
    }
}

/// The action bar on Today (spec 009, F9): "Tell Nudge anything…" with Nudge's mark; tap the words to type, the mic to
/// talk. Both grow it into the `ActionBox` on the keyboard: give the pill, the `ActionOrb` and the box one
/// `glassEffectID`.
public struct ActionBar: View {
    let onSoftPage: Bool
    let onType: () -> Void
    let onSpeak: () -> Void

    public init(onSoftPage: Bool = false, onType: @escaping () -> Void = {}, onSpeak: @escaping () -> Void = {}) {
        self.onSoftPage = onSoftPage
        self.onType = onType
        self.onSpeak = onSpeak
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button(action: onType) {
                HStack(spacing: NudgeSpace.s) {
                    NudgeMark(size: 17)
                    Text("Tell Nudge anything…").font(NudgeFont.body(16, .regular, relativeTo: .body))
                        .foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, NudgeSpace.l)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tell Nudge anything")
            Button(action: onSpeak) {
                Image(systemName: "mic.fill").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NudgeColor.maroon)
                    .frame(width: 40, height: 40)
                    .background(NudgeColor.maroon.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 5)
            .accessibilityLabel("Talk to Nudge")
        }
        .frame(maxWidth: .infinity)
        // At least the row's height; it grows with the largest text sizes rather than clipping its words.
        .frame(minHeight: NudgeChrome.rowHeight)
        .fixedSize(horizontal: false, vertical: true)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: onSoftPage)
    }
}

/// The action bar on Friends, Coming up and Notes (spec 009): Nudge as a small glass orb with its mark. Tapping it grows
/// it into the `ActionBox`.
public struct ActionOrb: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            NudgeMark(size: 19)
                .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: true)
        .accessibilityLabel("Tell Nudge anything")
    }
}

/// The box docked on the keyboard (spec 009): "＋ Promise" and "＋ Reminder" above it make one by hand, with no AI. Roomy
/// like a compose box, two lines tall when empty, it grows as the words wrap up to `tallest`, then scrolls (Tim,
/// 2026-12-15). Its button is the mic while it's empty, send once there are words, and stop while listening, in the
/// box's bottom-right corner.
public struct ActionBox: View {
    @Binding var text: String
    let listening: Bool
    let onSoftPage: Bool
    let typing: FocusState<Bool>.Binding
    let onPromise: () -> Void
    let onReminder: () -> Void
    let onSpeak: () -> Void
    let onSend: () -> Void
    let tallest: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The reader's text size, on the same curve as the words' `relativeTo: .body`.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    /// Above and below the words.
    private static let inside: CGFloat = 16
    /// Between the button and the box's edges: its bottom-right corner.
    private static let corner: CGFloat = 8

    /// - Parameters:
    ///   - listening: talking instead of typing: "Listening…" in place of the field, and stop as the button.
    ///   - typing: the field's focus, so the screen can raise and lower the keyboard with the box.
    ///   - onSend: send, or stop while listening.
    ///   - tallest: the most the box grows to: half the room above the keyboard. `nil` until that's known: five lines.
    public init(
        text: Binding<String>, listening: Bool, onSoftPage: Bool, typing: FocusState<Bool>.Binding,
        onPromise: @escaping () -> Void, onReminder: @escaping () -> Void, onSpeak: @escaping () -> Void,
        onSend: @escaping () -> Void, tallest: CGFloat? = nil
    ) {
        _text = text
        self.listening = listening
        self.onSoftPage = onSoftPage
        self.typing = typing
        self.onPromise = onPromise
        self.onReminder = onReminder
        self.onSpeak = onSpeak
        self.onSend = onSend
        self.tallest = tallest
    }

    /// One line of the box's words: DM Sans 17's own line height, at the reader's text size.
    private var lineHeight: CGFloat { Self.lineHeight(textScale) }

    /// One line of the box's words at `textScale`, the reader's text size on the `.body` curve.
    static func lineHeight(_ textScale: CGFloat) -> CGFloat {
        NudgeFonts.register()
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: "DM Sans"]), size: 17)
        return font.lineHeight * textScale
    }

    /// The empty box's height: its two lines and the room above and below them. The listening bar takes the same.
    static func emptyHeight(_ textScale: CGFloat) -> CGFloat { 2 * lineHeight(textScale) + 2 * inside }

    /// The most lines that fit in `tallest`, never fewer than the two it starts with.
    private var mostLines: Int {
        guard let tallest else { return 5 }
        return max(2, Int((tallest - 2 * Self.inside) / lineHeight))
    }

    private var talks: Bool { !listening && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeChrome.keyboardInset) {
            HStack(spacing: NudgeSpace.s) {
                makeChip("Promise", action: onPromise)
                makeChip("Reminder", action: onReminder)
            }
            .padding(.leading, NudgeSpace.xs)
            HStack(alignment: .bottom, spacing: NudgeSpace.s) {
                Group {
                    if listening {
                        HStack(spacing: NudgeSpace.s) {
                            ListeningBars(still: reduceMotion)
                            Text("Listening…").font(NudgeFont.body(17, .regular, relativeTo: .body))
                                .foregroundStyle(NudgeColor.inkSoft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        TextField("Tell Nudge anything…", text: $text, axis: .vertical)
                            .font(NudgeFont.body(17, .regular, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                            .lineLimit(2...mostLines)
                            .focused(typing)
                    }
                }
                // Listening keeps the empty box's two lines, so the box doesn't jump.
                .frame(minHeight: 2 * lineHeight)
                .padding(.vertical, Self.inside)
                button.padding(.bottom, Self.corner)
            }
            .padding(.leading, 18).padding(.trailing, Self.corner)
            .nudgeChromeGlass(in: RoundedRectangle(cornerRadius: 25), onSoftPage: onSoftPage, interactive: false)
        }
    }

    private var button: some View {
        Button(action: talks ? onSpeak : onSend) {
            Image(systemName: listening ? "stop.fill" : talks ? "mic.fill" : "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(talks ? NudgeColor.maroon : .white)
                .frame(width: 36, height: 36)
                .background(talks ? NudgeColor.maroon.opacity(0.12) : NudgeColor.maroonFill, in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: talks)
        .accessibilityLabel(listening ? "Stop" : talks ? "Talk instead" : "Send")
    }

    private func makeChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text(title).font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: onSoftPage)
        .accessibilityLabel("New \(title.lowercased())")
    }
}

/// A few bars breathing while Nudge listens; still with Reduce Motion.
struct ListeningBars: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(paused: still)) { context in
            let time = still ? 0 : context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule().fill(NudgeColor.maroon)
                        .frame(width: 3, height: 6 + 12 * abs(sin(time * 3 + Double(index) * 0.9)))
                }
            }
            .frame(height: 20)
        }
        .accessibilityHidden(true)
    }
}

/// Today's reminders (spec 009): a checklist and how many are left, beside the action bar. Tapping it, or swiping up on
/// it, opens the reminders tray from it. Reminders show only on Today.
public struct RemindersButton: View {
    let left: Int?
    let open: Bool
    let action: () -> Void

    /// - Parameters:
    ///   - left: reminders still to do today; `nil` hides the number (before F11, when there are none to count).
    ///   - open: the tray is open: the button turns berry.
    public init(left: Int?, open: Bool = false, action: @escaping () -> Void) {
        self.left = left
        self.open = open
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "checklist").font(.system(size: 16, weight: .semibold))
                if let left {
                    Text("\(left)").font(NudgeFont.body(16, .bold, relativeTo: .callout))
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(open ? NudgeColor.maroon : NudgeColor.ink)
            .frame(minWidth: 66, minHeight: NudgeChrome.rowHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: false)
        // A swipe up opens it too, like the tray it replaces. Once a finger moves, the swipe wins over the tap, so one
        // touch never runs both (from code review).
        .highPriorityGesture(
            DragGesture(minimumDistance: 10).onEnded { swipe in
                if swipe.translation.height < -20 && !open { action() }
            }
        )
        .accessibilityLabel(left.map { "Reminders, \($0) left" } ?? "Reminders")
    }
}

#Preview("Action bar: Today's pill and reminders, the orb") {
    VStack(spacing: NudgeSpace.l) {
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: 2) {}
        }
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: nil, open: true) {}
        }
    }
    .padding().frame(maxHeight: .infinity, alignment: .bottom).nudgeSky()
}

#Preview("The box: empty, words, long words (to 220 pt), listening") {
    @Previewable @State var empty = ""
    @Previewable @State var words = "Dinner with Priya Friday"
    @Previewable @State var long = String(
        repeating: "Remind me to bring Sam's jersey to the game on Thursday. ", count: 4)
    @Previewable @FocusState var typing: Bool
    VStack(spacing: NudgeSpace.xl) {
        ForEach(Array([$empty, $words, $long].enumerated()), id: \.offset) { _, text in
            ActionBox(
                text: text, listening: false, onSoftPage: true, typing: $typing, onPromise: {}, onReminder: {},
                onSpeak: {}, onSend: {}, tallest: 220)
        }
        ActionBox(
            text: $empty, listening: true, onSoftPage: true, typing: $typing, onPromise: {}, onReminder: {},
            onSpeak: {}, onSend: {})
        ActionOrb {}
    }
    .padding(NudgeChrome.keyboardInset).nudgeSoftPage()
}

#Preview("Action bar, dark") {
    @Previewable @State var words = "Call Leo Sunday"
    @Previewable @FocusState var typing: Bool
    VStack(spacing: NudgeSpace.l) {
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: 1) {}
        }
        ActionBox(
            text: $words, listening: false, onSoftPage: true, typing: $typing, onPromise: {}, onReminder: {},
            onSpeak: {}, onSend: {})
        ActionOrb {}
    }
    .padding().nudgeSoftPage().preferredColorScheme(.dark)
}

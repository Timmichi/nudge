import SwiftUI

/// A glass chip on the sky: the streak, the stars, or a round icon button (the Chip card, approved 2026-11-28).
public struct Chip: View {
    let icon: AnyView
    let text: String?
    /// Quieter words after the number (" / 800").
    let after: String?
    let label: String
    let action: (() -> Void)?
    /// The warm glow round the streak chip as the streak goes up.
    let glow: Bool
    /// No glass: the art and its number alone.
    let plain: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - text: the number next to the icon; `nil` makes a round icon button.
    ///   - label: what VoiceOver says, like "41 day streak" or "Settings".
    ///   - action: what a tap does; `nil` for a chip that only shows something.
    public init(
        systemImage: String, tint: Color = NudgeColor.ink, text: String? = nil, label: String,
        action: (() -> Void)? = nil
    ) {
        self.icon = AnyView(Image(systemName: systemImage).foregroundStyle(tint))
        self.text = text
        self.after = nil
        self.label = label
        self.action = action
        self.glow = false
        self.plain = false
    }

    /// A chip with drawn art for its icon (the streak's flame, the stars' star).
    /// - Parameters:
    ///   - after: quieter, smaller words after the number, such as the week's limit in "770 / 800".
    ///   - glow: a warm glow round the chip, while the streak goes up (frame `UpNext/check-in cleared · flame`). The
    ///     screen animates it on and off, and the number rolls up as its text changes.
    ///   - plain: no glass, so Today's streak and stars don't read as more days above the day strip.
    public init(
        text: String? = nil, after: String? = nil, label: String, action: (() -> Void)? = nil, glow: Bool = false,
        plain: Bool = false, @ViewBuilder icon: () -> some View
    ) {
        self.icon = AnyView(icon())
        self.text = text
        self.after = after
        self.label = label
        self.action = action
        self.glow = glow
        self.plain = plain
    }

    public var body: some View {
        if let action {
            Button(action: action) { chip }.buttonStyle(.plain).accessibilityLabel(label)
        } else {
            chip.accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }

    private var chip: some View {
        HStack(spacing: NudgeCount.chipGap) {
            icon.accessibilityHidden(true)
            // A number rolls to its new value (the stars counting up as they land).
            if let text {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(text).foregroundStyle(NudgeColor.ink).contentTransition(.numericText())
                    if let after { Text(after).font(NudgeFont.pillDetail).foregroundStyle(NudgeColor.inkSoft) }
                }
                .lineLimit(1)
            }
        }
        .font(NudgeFont.chip)
        .padding(.horizontal, text == nil ? 0 : plain ? NudgeCount.plainSide : NudgeCount.chipSide)
        .frame(minWidth: 42, minHeight: 42)
        // Its own width, padding and all: in the header's row a chip was squeezed to about 60 pt, its art and number
        // spilling over the padding, which is what made the streak and stars look squished (Tim, 2026-12-13). At the
        // accessibility text sizes the row can squeeze it again, so Settings stays on screen.
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        .modifier(ChipGlass(plain: plain))
        .contentShape(Capsule())
        .overlay {
            if glow {
                Capsule().fill(NudgeColor.flameGlow.opacity(0.15))
                    .overlay(Capsule().strokeBorder(NudgeColor.flameGlow.opacity(0.8), lineWidth: 1.5))
                    .shadow(color: NudgeColor.flameGlow.opacity(0.6), radius: 9)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
    }
}

/// A chip's glass capsule, or nothing for a plain one.
private struct ChipGlass: ViewModifier {
    let plain: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if plain { content } else { content.nudgeGlass(.chip, in: Capsule()) }
    }
}

/// A friend in the day strip: their photo circle (initials until contact photos), with how many bubbles they have that
/// day and, on today, how many of those are still open.
public struct StripFace: Sendable {
    public let name: String
    public let photo: Image?
    public let count: Int
    /// On today: their bubbles not yet answered. 0 lights their face up (Tim, 2026-12-14). Other days leave it 0.
    public let left: Int
    public init(name: String, photo: Image? = nil, count: Int = 1, left: Int = 0) {
        self.name = name
        self.photo = photo
        self.count = count
        self.left = left
    }

    /// Everything for them today is answered.
    public var cleared: Bool { left == 0 }
}

/// Today's friends on today's card (the motion prototype's `FaceStack`): side by side with a small gap, faded and grey
/// with a dashed rim while something for them is open, in colour with a check once all of it is answered. A friend with
/// more than one bubble today shows on a small badge how many are still open, down to 1 (the prototype's). Past `limit`
/// faces the rest fold into "+N" (spec F3).
public struct FaceStack: View {
    let faces: [StripFace]
    let size: CGFloat
    let limit: Int
    /// On the dark (picked) card: brighter open faces and a gold count badge.
    let onDark: Bool

    public init(_ faces: [StripFace], size: CGFloat = 22, limit: Int = 5, onDark: Bool = false) {
        self.faces = faces
        self.size = size
        self.limit = max(1, limit)
        self.onDark = onDark
    }

    public var body: some View {
        let shown = faces.count > limit ? Array(faces.prefix(limit - 1)) : faces
        HStack(spacing: size * 0.3) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, face in photo(face) }
            if faces.count > shown.count {
                Text("+\(faces.count - shown.count)")
                    .font(NudgeFont.body(size * 0.42, .bold, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: size, height: size)
                    .background(Circle().fill(NudgeColor.onFill))
            }
        }
    }

    private func photo(_ face: StripFace) -> some View {
        PersonPhoto(name: face.name, photo: face.photo, size: size)
            .grayscale(face.cleared ? 0 : 1)
            .opacity(face.cleared ? 1 : (onDark ? 0.7 : 0.45))
            .background(Circle().fill(NudgeColor.onFill).padding(-1.5))
            .overlay(
                Circle()
                    .stroke(
                        NudgeColor.inkSoft.opacity(face.cleared ? 0 : 0.6),
                        style: StrokeStyle(lineWidth: 1, dash: [2.5, 2])
                    )
                    .padding(-1.5)
            )
            .overlay(alignment: .topTrailing) {
                if !face.cleared && face.count > 1 {
                    Text("\(face.left)")
                        .font(NudgeFont.body(size * 0.4, .heavy, relativeTo: .caption2))
                        .foregroundStyle(onDark ? NudgeColor.toastActionInk : NudgeColor.onFill)
                        .frame(width: size * 0.5, height: size * 0.5)
                        .background(Circle().fill(onDark ? NudgeColor.gold : NudgeColor.toastActionInk))
                        .offset(x: size * 0.18, y: -size * 0.14)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if face.cleared {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(NudgeColor.onFill, NudgeColor.sage)
                        .offset(x: size * 0.12, y: size * 0.12)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(face.cleared ? 1 : 0.94)
            .animation(.spring(response: 0.35, dampingFraction: 0.5), value: face.cleared)
            .animation(.snappy, value: face.left)
    }
}

/// A day's friends small and stacked, as on a day pill and today's pill on another day (the motion prototype's): up to
/// `limit` photos overlapping, then "+N". With `dimOpen` (today) a friend with something still open is grey and faded.
struct StackedFaces: View {
    let faces: [StripFace]
    let limit: Int
    var dimOpen = false
    var countColor: Color = NudgeColor.inkSoft
    private let size: CGFloat = 20

    var body: some View {
        HStack(spacing: -6) {
            ForEach(Array(faces.prefix(limit).enumerated()), id: \.offset) { _, face in
                PersonPhoto(name: face.name, photo: face.photo, size: size)
                    .grayscale(dimOpen && !face.cleared ? 1 : 0)
                    .opacity(dimOpen && !face.cleared ? 0.6 : 1)
                    .background(Circle().fill(NudgeColor.onFill).padding(-1.5))
            }
            if faces.count > limit {
                Text("+\(faces.count - limit)").font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                    .foregroundStyle(countColor).padding(.leading, 9)
            }
        }
        .frame(height: size)
    }
}

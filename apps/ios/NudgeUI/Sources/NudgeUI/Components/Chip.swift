import SwiftUI

/// A glass chip on the sky: the streak, the stars, or a round icon button (the Chip card, approved 2026-11-28).
public struct Chip: View {
    let icon: AnyView
    let text: String?
    let label: String
    let action: (() -> Void)?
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
        self.label = label
        self.action = action
    }

    /// A chip with drawn art for its icon (the streak's flame, the stars' star).
    public init(text: String? = nil, label: String, action: (() -> Void)? = nil, @ViewBuilder icon: () -> some View) {
        self.icon = AnyView(icon())
        self.text = text
        self.label = label
        self.action = action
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
            if let text { Text(text).foregroundStyle(NudgeColor.ink).lineLimit(1) }
        }
        .font(NudgeFont.chip)
        .padding(.horizontal, text == nil ? 0 : NudgeCount.chipSide)
        .frame(minWidth: 42, minHeight: 42)
        // Its own width, padding and all: in the header's row a chip was squeezed to about 60 pt, its art and number
        // spilling over the padding, which is what made the streak and stars look squished (Tim, 2026-12-13). At the
        // accessibility text sizes the row can squeeze it again, so Settings stays on screen.
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        .nudgeGlass(.chip, in: Capsule())
    }
}

/// A friend in the day strip: their photo circle (initials until contact photos), with how many bubbles they have that
/// day.
public struct StripFace: Sendable {
    public let name: String
    public let photo: Image?
    public let count: Int
    public init(name: String, photo: Image? = nil, count: Int = 1) {
        self.name = name
        self.photo = photo
        self.count = count
    }
}

/// Up to `limit` small photo circles, overlapping, each with a count badge when that friend has more than one bubble,
/// then "+N" (spec F3, the day strip).
public struct FaceStack: View {
    let faces: [StripFace]
    let size: CGFloat
    let limit: Int
    /// The "+N" count's colour: soft ink on glass, white on a dark (picked) pill so it stays readable.
    let countColor: Color

    public init(_ faces: [StripFace], size: CGFloat = 26, limit: Int = 5, countColor: Color = NudgeColor.inkSoft) {
        self.faces = faces
        self.size = size
        self.limit = max(0, limit)
        self.countColor = countColor
    }

    public var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(faces.prefix(limit).enumerated()), id: \.offset) { index, face in
                PersonPhoto(name: face.name, photo: face.photo, size: size)
                    .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1.5))
                    .overlay(alignment: .topTrailing) {
                        if face.count > 1 {
                            Text("\(face.count)").font(NudgeFont.body(9, .heavy, relativeTo: .caption2))
                                .foregroundStyle(.white).padding(.horizontal, 4)
                                .background(NudgeColor.maroonFill, in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                    }
                    // Earlier faces sit on top, so a count badge isn't covered by the next face.
                    .zIndex(Double(limit - index))
            }
            if faces.count > limit {
                Text("+\(faces.count - limit)").font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                    .foregroundStyle(countColor).padding(.leading, size * 0.35)
            }
        }
    }
}

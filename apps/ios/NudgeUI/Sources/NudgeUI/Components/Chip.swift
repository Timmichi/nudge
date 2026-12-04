import SwiftUI

/// A glass chip on the sky: the streak, the stars, or a round icon button (the Chip card, approved 2026-11-28).
public struct Chip: View {
    let systemImage: String
    let tint: Color
    let text: String?

    /// - Parameters:
    ///   - text: the number next to the icon; `nil` makes a round icon button.
    public init(systemImage: String, tint: Color = NudgeColor.ink, text: String? = nil) {
        self.systemImage = systemImage
        self.tint = tint
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).foregroundStyle(tint).accessibilityHidden(true)
            if let text { Text(text).foregroundStyle(NudgeColor.ink).lineLimit(1) }
        }
        .fixedSize()
        .font(NudgeFont.chip)
        .padding(.horizontal, text == nil ? 0 : NudgeSpace.m)
        .frame(minWidth: 42, minHeight: 42)
        .nudgeGlass(.chip, in: Capsule())
    }
}

/// Up to `limit` small faces, overlapping, then "+N".
public struct FaceStack: View {
    let faces: [Image?]
    let size: CGFloat
    let limit: Int

    public init(_ faces: [Image?], size: CGFloat = 26, limit: Int = 5) {
        self.faces = faces
        self.size = size
        self.limit = limit
    }

    public var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(faces.prefix(limit).enumerated()), id: \.offset) { _, face in
                Face(image: face, size: size)
            }
            if faces.count > limit {
                Text("+\(faces.count - limit)").font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.inkSoft).padding(.leading, size * 0.35)
            }
        }
    }
}

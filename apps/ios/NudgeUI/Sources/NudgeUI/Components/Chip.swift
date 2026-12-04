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

/// A friend's face in the day strip, with how many bubbles they have that day.
public struct StripFace: Sendable {
    public let image: Image?
    public let count: Int
    public init(_ image: Image?, count: Int = 1) {
        self.image = image
        self.count = count
    }
}

/// Up to `limit` small faces, overlapping, each with a count badge when that friend has more than one bubble, then
/// "+N" (spec F3, the day strip).
public struct FaceStack: View {
    let faces: [StripFace]
    let size: CGFloat
    let limit: Int

    public init(_ faces: [StripFace], size: CGFloat = 26, limit: Int = 5) {
        self.faces = faces
        self.size = size
        self.limit = limit
    }

    public var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(faces.prefix(limit).enumerated()), id: \.offset) { index, face in
                Face(image: face.image, size: size)
                    .overlay(alignment: .topTrailing) {
                        if face.count > 1 {
                            Text("\(face.count)").font(NudgeFont.body(9, .heavy, relativeTo: .caption2))
                                .foregroundStyle(.white).padding(.horizontal, 4)
                                .background(NudgeColor.maroon, in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                    }
                    // Earlier faces sit on top, so a count badge isn't covered by the next face.
                    .zIndex(Double(limit - index))
            }
            if faces.count > limit {
                Text("+\(faces.count - limit)").font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                    .foregroundStyle(NudgeColor.inkSoft).padding(.leading, size * 0.35)
            }
        }
    }
}

import SwiftUI

/// The page behind Nudge's screens (spec F3: "the gradient and backdrop circles are one layer behind the whole screen,
/// header and bottom bar included"; frame `UpNext/default`): the sky's gradient with four big faint rings and four
/// tiny bubbles. It fills the whole screen, safe areas included, so nothing stops at a hard line. Dark (Obsidian) has
/// no rings on the board, so it's the gradient alone.
public struct NudgeSky: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            // The frame is 402 pt wide; the rings keep their place and size relative to the screen's width.
            let scale = geo.size.width / 402
            ZStack(alignment: .topLeading) {
                NudgeColor.sky
                if scheme == .light {
                    ForEach(Self.rings.indices, id: \.self) { index in
                        ring(Self.rings[index], scale: scale)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(_ ring: Ring, scale: CGFloat) -> some View {
        let size = ring.size * scale
        return Circle()
            .fill(.white.opacity(ring.tiny ? 0.2 : 0.12))
            .overlay(Circle().strokeBorder(.white.opacity(ring.tiny ? 0.8 : 0.45), lineWidth: ring.tiny ? 1 : 1.5))
            .frame(width: size, height: size)
            .offset(x: ring.x * scale, y: ring.y * scale)
    }

    struct Ring {
        /// Top left corner and width, in the 402 × 874 frame's points (the frame's top is the screen's top).
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        /// The four small bubbles are brighter than the four big rings.
        let tiny: Bool
    }

    /// The circles from `UpNext/default`: "Backdrop circle" and "Tiny bubble".
    static let rings: [Ring] = [
        Ring(x: 150, y: -90, size: 340, tiny: false),
        Ring(x: -90, y: 82, size: 300, tiny: false),
        Ring(x: 210, y: 302, size: 320, tiny: false),
        Ring(x: -60, y: 452, size: 240, tiny: false),
        Ring(x: 214, y: 452, size: 30, tiny: true),
        Ring(x: 372, y: 312, size: 20, tiny: true),
        Ring(x: 2, y: 318, size: 16, tiny: true),
        Ring(x: 176, y: 592, size: 22, tiny: true),
    ]
}

extension View {
    /// Puts the sky (gradient and backdrop circles) behind this view, across the whole screen.
    public func nudgeSky() -> some View {
        background { NudgeSky() }
    }
}

#Preview("Sky") {
    Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(NudgeSpace.page)
        .nudgeSky()
}

#Preview("Sky, dark") {
    Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(NudgeSpace.page)
        .nudgeSky()
        .preferredColorScheme(.dark)
}

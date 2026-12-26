import SwiftUI

/// The page behind Today (spec F3: "the gradient and backdrop circles are one layer behind the whole screen,
/// header and bottom bar included"; the final Today frame and `Obsidian/today`): the sky's gradient with four big
/// faint circles, and in light four tiny bubbles too. It fills the whole screen, safe areas included, so nothing stops
/// at a hard line.
public struct NudgeSky: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            // The frame is 402 pt wide; the rings keep their place and size relative to the screen's width.
            let scale = geo.size.width / 402
            ZStack(alignment: .topLeading) {
                NudgeColor.sky
                // Obsidian has the four big circles but no tiny bubbles.
                ForEach(Self.rings.indices, id: \.self) { index in
                    if scheme == .light || !Self.rings[index].tiny {
                        ring(Self.rings[index], scale: scale)
                    }
                }
            }
            // Some circles hang past the screen's edge. Clipped to the whole screen (safe areas included, so the sky
            // still runs behind the status bar), they never show on the next screen during a push.
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(_ ring: Ring, scale: CGFloat) -> some View {
        let size = ring.size * scale
        return Circle()
            .fill(fill(tiny: ring.tiny))
            .overlay(
                Circle().strokeBorder(.white.opacity(edge(tiny: ring.tiny)), lineWidth: lineWidth(tiny: ring.tiny))
            )
            .frame(width: size, height: size)
            .offset(x: ring.x * scale, y: ring.y * scale)
    }

    /// Light: a flat white wash. Obsidian: a faint glass lit from the top left, like its bubbles.
    private func fill(tiny: Bool) -> AnyShapeStyle {
        if scheme == .dark {
            return AnyShapeStyle(
                EllipticalGradient(
                    stops: [
                        .init(color: .white.opacity(0.05), location: 0),
                        .init(color: .white.opacity(0.008), location: 0.6),
                        .init(color: .white.opacity(0.03), location: 1),
                    ],
                    center: UnitPoint(x: 0.3, y: 0.24), startRadiusFraction: 0, endRadiusFraction: 0.83))
        }
        return AnyShapeStyle(.white.opacity(tiny ? 0.2 : 0.12))
    }

    private func edge(tiny: Bool) -> Double { scheme == .dark ? 0.06 : tiny ? 0.8 : 0.45 }
    private func lineWidth(tiny: Bool) -> CGFloat { scheme == .dark || tiny ? 1 : 1.5 }

    struct Ring {
        /// Top left corner and width, in the 402 × 874 frame's points (the frame's top is the screen's top).
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        /// The four small bubbles are brighter than the four big rings.
        let tiny: Bool
    }

    /// The circles from the final Today frame ("Backdrop circle" and "Tiny bubble"); `Obsidian/today` puts its four big ones
    /// in the same places.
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

    /// Puts the soft page behind this view, across the whole screen: Friends, Coming up and Settings. Only Today has
    /// the sky.
    public func nudgeSoftPage() -> some View {
        background { NudgeSoftPage() }
    }

    /// A white card on the soft page, with a hairline edge and a soft shadow (spec 009): Friends' groups, Coming up's
    /// rows.
    public func nudgeCard(radius: CGFloat = NudgeRadius.field + 2) -> some View {
        background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(NudgeColor.cardEdge, lineWidth: 1))
            .shadow(color: NudgeColor.cardShadow, radius: 8, y: 2)
    }
}

/// The soft page (spec 009): a cool off-white with a faint wash of Today's sky over the top quarter, so the list tabs
/// feel related to Today. Obsidian's near-black in dark, with no wash.
public struct NudgeSoftPage: View {
    public init() {}

    public var body: some View {
        NudgeColor.softPage
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [NudgeColor.skyWash.opacity(0.08), NudgeColor.skyWash.opacity(0)], startPoint: .top,
                    endPoint: .bottom
                )
                .containerRelativeFrame(.vertical) { height, _ in height * 0.25 }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The chat's page (Tim, 2026-12-23: "Also i feel like nudge chat should be a hazy glass"; spec 010, "Where it lives"): a
/// strong blur of what's behind it under a thin white in light and a thin near-black in dark, with a bright edge. With
/// Reduce Transparency, the solid soft page. `GrowingPage` draws it under its page.
public struct NudgeChatPage<S: Shape>: View {
    let shape: S
    let seen: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// - Parameter seen: 0 to 1 as it fades in. Each layer fades on its own: in a group that fades, the blur has nothing
    ///   behind it to blur.
    public init(shape: S, seen: Double = 1) {
        self.shape = shape
        self.seen = seen
    }

    public var body: some View {
        ZStack {
            if reduceTransparency {
                shape.fill(NudgeColor.softPage).opacity(seen)
            } else {
                shape.fill(.ultraThinMaterial).opacity(seen)
                shape.fill(gradient(NudgeGlass.chatTint(dark: scheme == .dark))).opacity(seen)
                // Half of the line falls outside the shape and is cut off.
                shape.stroke(gradient(edge), lineWidth: scheme == .dark ? 2 : 3).clipShape(shape).opacity(seen)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var edge: (top: Color, bottom: Color) {
        scheme == .dark ? (.white.opacity(0.14), .white.opacity(0.14)) : (.white, .white.opacity(0.3))
    }

    private func gradient(_ colors: (top: Color, bottom: Color)) -> LinearGradient {
        LinearGradient(colors: [colors.top, colors.bottom], startPoint: .top, endPoint: .bottom)
    }
}

#Preview("Sky") {
    Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(NudgeSpace.page)
        .nudgeSky()
}

#Preview("Soft page and a card") {
    VStack(alignment: .leading, spacing: NudgeSpace.m) {
        Text("Friends").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
        Text("Sam · Rhythm due Thu").font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading).padding(NudgeSpace.l).nudgeCard()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(NudgeSpace.page)
    .nudgeSoftPage()
}

#Preview("Sky, dark") {
    Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(NudgeSpace.page)
        .nudgeSky()
        .preferredColorScheme(.dark)
}

#Preview("Chat page") {
    VStack(alignment: .leading, spacing: NudgeSpace.m) {
        Text("Here's a plan for Noah.").foregroundStyle(NudgeColor.ink)
        Text("Moved to Sunday · Undo").foregroundStyle(NudgeColor.inkSoft)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(NudgeSpace.l)
    .background { NudgeChatPage(shape: RoundedRectangle(cornerRadius: NudgeRadius.card)) }
    .nudgeSky()
}

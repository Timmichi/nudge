import SwiftUI

/// The three glass recipes from the final screens: one for bubbles, one for chips and buttons on the sky, one for
/// sheets. Each is a background for any shape, so a bubble, a capsule and a sheet share one look.
public enum NudgeGlass {
    /// Bubbles: a clear lens, lit from the top left, with a soft blue edge at the bottom right.
    case bubble
    /// Chips, the day strip's pills and round buttons on Today.
    case chip
    /// Sheets: frosted, floating.
    case sheet
}

extension View {
    /// Puts `glass` behind this view, in `shape`.
    public func nudgeGlass(_ glass: NudgeGlass, in shape: some InsettableShape) -> some View {
        background { GlassBackground(glass: glass, shape: shape) }
    }
}

private struct GlassBackground<S: InsettableShape>: View {
    let glass: NudgeGlass
    let shape: S
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        switch glass {
        case .bubble:
            // Dark is Obsidian: clear glass you can barely see, a hairline rim lit on one side, a deep shadow.
            shape
                .fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: .white.opacity(dark ? 0.11 : 0.72), location: 0),
                            .init(color: .white.opacity(dark ? 0.024 : 0.28), location: dark ? 0.6 : 0.55),
                            .init(color: dark ? .white.opacity(0.063) : Color(hex: 0xCFE4FB).opacity(0.2), location: 1),
                        ],
                        center: UnitPoint(x: 0.3, y: 0.24), startRadiusFraction: 0, endRadiusFraction: 0.83
                    )
                    .shadow(.inner(color: .white.opacity(dark ? 0.18 : 0.9), radius: dark ? 2 : 5, x: 4, y: 6))
                    .shadow(.inner(color: Color(hex: 0x5F9BE0).opacity(dark ? 0 : 0.3), radius: 8, x: -6, y: -9))
                )
                // Light: iOS 26's clear Liquid Glass bends the sky behind the bubble without frosting it, so the blue
                // shows through as in the frames (frosting greyed it). Obsidian stays bare: any glass greys it on black.
                .modifier(
                    LiquidGlass(
                        shape: shape, glass: dark ? .identity : .clear,
                        solid: dark ? Color(hex: 0x121319) : Color(hex: 0xE6F0FB))
                )
                .overlay {
                    if dark { ObsidianSpecular().clipShape(shape) } else { Shine().clipShape(shape) }
                }
                .overlay(shape.strokeBorder(dark ? obsidianRim : rim, lineWidth: dark ? 1 : 1.5))
                .background(
                    OutsideShadow(
                        shape: shape, color: dark ? .black.opacity(0.7) : Color(hex: 0x2A5A9A).opacity(0.18),
                        radius: dark ? 15 : 13, y: dark ? 14 : 12))
        case .chip:
            if dark {
                // Obsidian: a flat 5% white wash and a hairline.
                shape.fill(.white.opacity(0.05))
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.35), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom
                        )
                        .shadow(.inner(color: .white.opacity(0.7), radius: 1.5, x: 1, y: 2))
                        .shadow(.inner(color: Color(hex: 0x7FA6D9).opacity(0.25), radius: 3, x: -1, y: -3))
                    )
                    // Regular, not clear: chips float over moving bubbles and rows, so their words need the blur.
                    .modifier(LiquidGlass(shape: shape, glass: .regular, solid: Color(hex: 0xEEF4FB)))
                    .overlay(shape.strokeBorder(rim, lineWidth: 1))
                    .background(OutsideShadow(shape: shape, color: Color(hex: 0x2A4A7A).opacity(0.15), radius: 8, y: 6))
            }
        case .sheet:
            // Dark is Obsidian: the same black one step lighter (0x121319), with a hairline.
            shape
                .fill(
                    LinearGradient(
                        colors: dark
                            ? [Color(hex: 0x121319).opacity(0.97), Color(hex: 0x121319).opacity(0.97)]
                            : [.white.opacity(0.75), .white.opacity(0.62)],
                        startPoint: .top, endPoint: .bottom)
                )
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(dark ? 0.12 : 0.7), lineWidth: 1))
                .background(
                    OutsideShadow(
                        shape: shape, color: dark ? .black.opacity(0.7) : Color(hex: 0x1C2742).opacity(0.12),
                        radius: 15, y: 8))
        }
    }

    /// The bright-dim-bright rim that makes glass read as glass.
    private var rim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white, location: 0),
                .init(color: .white.opacity(0.3), location: 0.5),
                .init(color: .white.opacity(0.8), location: 1),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Obsidian's bubble rim: faint at the top left, catching the light at the bottom right.
    private var obsidianRim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.08), location: 0),
                .init(color: .white.opacity(0.18), location: 0.5),
                .init(color: .white.opacity(0.65), location: 1),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// iOS 26's Liquid Glass behind a glass recipe (`.identity` for none). With Reduce Transparency on, a solid fill
/// instead, so the words never sit on a moving background. One view tree either way, so switching modes never pops the
/// fill.
private struct LiquidGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let glass: Glass
    let solid: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .glassEffect(reduceTransparency ? .identity : glass, in: shape)
            .background(reduceTransparency ? solid : .clear, in: shape)
    }
}

/// The light bubble's shine (the frames' "Shine"): a soft white highlight on the rim at the top left, which makes the
/// bubble read as a sphere rather than a disc. Measured on the exported final Today frame, for a 145 pt bubble: 38 × 19,
/// tilted along the rim, its centre 42 pt in and 19 pt down.
private struct Shine: View {
    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) / 145
            Ellipse().fill(.white)
                .frame(width: 38 * d, height: 19 * d)
                .rotationEffect(.degrees(-22))
                .blur(radius: 2.5 * d)
                .position(x: 42 * d, y: 19 * d)
        }
        .allowsHitTesting(false)
    }
}

/// Obsidian's bubble highlight (`Obsidian/today`'s "Specular"): a thin crescent of light just inside the rim at the top
/// left, instead of a shine blob. On a 170 pt bubble it sits 5 pt in, is 4% of its radius thick, and runs from 202° to
/// 252° (clockwise from the right).
private struct ObsidianSpecular: View {
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let inset = side * 5 / 170
            let thickness = (side / 2 - inset) * 0.04
            Circle()
                .inset(by: inset + thickness / 2)
                .trim(from: 202.0 / 360, to: 252.0 / 360)
                .stroke(.white.opacity(0.65), lineWidth: thickness)
        }
        .allowsHitTesting(false)
    }
}

/// A drop shadow drawn only outside `shape`, so it never shows through the translucent glass above it.
private struct OutsideShadow<S: InsettableShape>: View {
    let shape: S
    let color: Color
    let radius: CGFloat
    let y: CGFloat

    var body: some View {
        shape.fill(color).blur(radius: radius).offset(y: y)
            .mask {
                Rectangle().padding(-3 * radius - abs(y))
                    .overlay(shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
            .allowsHitTesting(false)
    }
}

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
                // Frosting greys the glass on black, so Obsidian's bubbles are left clear.
                .background(dark ? AnyShapeStyle(.clear) : AnyShapeStyle(.ultraThinMaterial), in: shape)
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
                    .background(.ultraThinMaterial, in: shape)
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

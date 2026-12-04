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
            shape
                .fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: .white.opacity(dark ? 0.16 : 0.72), location: 0),
                            .init(color: .white.opacity(dark ? 0.06 : 0.28), location: 0.55),
                            .init(color: Color(light: 0xCFE4FB, dark: 0x3D6FC4).opacity(0.2), location: 1),
                        ],
                        center: UnitPoint(x: 0.3, y: 0.24), startRadiusFraction: 0, endRadiusFraction: 0.83
                    )
                    .shadow(.inner(color: .white.opacity(dark ? 0.25 : 0.9), radius: 5, x: 4, y: 6))
                    .shadow(.inner(color: Color(light: 0x5F9BE0, dark: 0x86AEF5).opacity(0.3), radius: 8, x: -6, y: -9))
                )
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(rim(dark), lineWidth: 1.5))
                .background(
                    OutsideShadow(
                        shape: shape, color: Color(light: 0x2A5A9A, dark: 0x000000).opacity(0.18), radius: 13, y: 12))
        case .chip:
            shape
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(dark ? 0.14 : 0.35), .white.opacity(dark ? 0.05 : 0.12)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .shadow(.inner(color: .white.opacity(dark ? 0.2 : 0.7), radius: 1.5, x: 1, y: 2))
                    .shadow(
                        .inner(color: Color(light: 0x7FA6D9, dark: 0x86AEF5).opacity(0.25), radius: 3, x: -1, y: -3))
                )
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(rim(dark), lineWidth: 1))
                .background(
                    OutsideShadow(
                        shape: shape, color: Color(light: 0x2A4A7A, dark: 0x000000).opacity(0.15), radius: 8, y: 6))
        case .sheet:
            shape
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(dark ? 0.1 : 0.75), .white.opacity(dark ? 0.06 : 0.62)],
                        startPoint: .top, endPoint: .bottom)
                )
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(dark ? 0.15 : 0.7), lineWidth: 1))
                .background(
                    OutsideShadow(
                        shape: shape, color: Color(light: 0x1C2742, dark: 0x000000).opacity(0.12), radius: 15, y: 8))
        }
    }

    /// The bright-dim-bright rim that makes glass read as glass.
    private func rim(_ dark: Bool) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(dark ? 0.35 : 1), location: 0),
                .init(color: .white.opacity(dark ? 0.08 : 0.3), location: 0.5),
                .init(color: .white.opacity(dark ? 0.25 : 0.8), location: 1),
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

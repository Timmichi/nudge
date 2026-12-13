import SwiftUI

/// The glass recipes from the final screens: bubbles, chips and buttons on the sky, the bars at the bottom, and
/// sheets. Each is a background for any shape, so a bubble, a capsule and a sheet share one look.
public enum NudgeGlass {
    /// Bubbles: a clear lens, lit from the top left, with a soft blue edge at the bottom right.
    case bubble
    /// Chips, the day strip's pills and round buttons on Today: clear Liquid Glass, so bubbles show through sharp.
    case chip
    /// The reminders tray, the action bar's field and the tab bar: regular Liquid Glass, like the system's tab bar, so
    /// their words stay readable while bubbles pass behind them.
    case bar
    /// Sheets: frosted, floating.
    case sheet
}

extension View {
    /// Puts `glass` behind this view, in `shape`.
    public func nudgeGlass(_ glass: NudgeGlass, in shape: some InsettableShape) -> some View {
        modifier(NudgeGlassModifier(glass: glass, shape: shape))
    }
}

/// The recipe's drawing behind the view, then iOS 26's Liquid Glass behind both. The glass goes on the view itself, not
/// on a background shape, so a `GlassEffectContainer` around several of them draws their glass under their words. With
/// Reduce Transparency on, a solid fill instead, so the words never sit on a moving background. One view tree either
/// way, so switching modes never pops the fill.
private struct NudgeGlassModifier<S: InsettableShape>: ViewModifier {
    let glass: NudgeGlass
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background { GlassBackground(glass: glass, shape: shape) }
            .glassEffect(reduceTransparency ? .identity : liquid, in: shape)
            .background(reduceTransparency ? solid : .clear, in: shape)
    }

    /// Clear for bubbles and chips, so what passes behind shows through sharp; regular for the bars, whose words need
    /// the blur. Obsidian's bubbles stay bare: any glass greys them on black. Sheets keep their own frosting.
    private var liquid: Glass {
        // Obsidian's chips and bars are near-black glass, so the glass is tinted toward black there.
        let obsidian = Color.black.opacity(0.45)
        switch (glass, scheme == .dark) {
        case (.bubble, true), (.sheet, _): return .identity
        case (.bubble, false), (.chip, false): return .clear
        case (.chip, true): return .clear.tint(obsidian)
        case (.bar, false): return .regular
        case (.bar, true): return .regular.tint(obsidian)
        }
    }

    private var solid: Color {
        switch (glass, scheme == .dark) {
        case (.bubble, true): Color(hex: 0x121319)
        case (.bubble, false): Color(hex: 0xE6F0FB)
        case (.chip, true), (.bar, true): Color(hex: 0x16181F)
        case (.chip, false), (.bar, false): Color(hex: 0xEEF4FB)
        // A sheet's material already turns solid under Reduce Transparency.
        case (.sheet, _): .clear
        }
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
                            // Light: thin enough that the sky's circles show through the middle, as in the frames.
                            .init(color: .white.opacity(dark ? 0.11 : 0.5), location: 0),
                            .init(color: .white.opacity(dark ? 0.024 : 0.12), location: dark ? 0.6 : 0.55),
                            .init(color: dark ? .white.opacity(0.063) : Color(hex: 0xCFE4FB).opacity(0.2), location: 1),
                        ],
                        center: UnitPoint(x: 0.3, y: 0.24), startRadiusFraction: 0, endRadiusFraction: 0.83
                    )
                    .shadow(.inner(color: .white.opacity(dark ? 0.18 : 0.9), radius: dark ? 2 : 5, x: 4, y: 6))
                    .shadow(.inner(color: Color(hex: 0x5F9BE0).opacity(dark ? 0 : 0.3), radius: 8, x: -6, y: -9))
                )
                .overlay {
                    if dark { ObsidianSpecular().clipShape(shape) } else { Shine().clipShape(shape) }
                }
                .overlay(shape.strokeBorder(dark ? obsidianRim : rim, lineWidth: dark ? 1 : 1.5))
                .background(
                    OutsideShadow(
                        shape: shape, color: dark ? .black.opacity(0.7) : Color(hex: 0x2A5A9A).opacity(0.18),
                        radius: dark ? 15 : 13, y: dark ? 14 : 12))
        case .chip, .bar:
            // The glass is the material; the wash on top is only a faint light from above, so what passes behind
            // stays visible. Obsidian: a 5% white wash and a hairline (`Obsidian/today`).
            shape
                .fill(
                    LinearGradient(
                        colors: dark
                            ? [.white.opacity(0.05), .white.opacity(0.05)]
                            : [.white.opacity(0.2), .white.opacity(0.04)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .shadow(.inner(color: .white.opacity(dark ? 0 : 0.7), radius: 1.5, x: 1, y: 2))
                )
                .overlay(
                    shape.strokeBorder(
                        dark ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(rim), lineWidth: 1)
                )
                .background(
                    OutsideShadow(
                        shape: shape, color: dark ? .black.opacity(0.4) : Color(hex: 0x2A4A7A).opacity(0.12),
                        radius: 8, y: 6))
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

import SwiftUI

/// The three glass recipes, ported from the motion prototype in light (Tim's reference, 2026-12-13) and from the
/// Obsidian frames in dark: one for bubbles, one for chips and buttons on the sky, one for sheets. Each is a background
/// for any shape, so a bubble, a capsule and a sheet share one look.
public enum NudgeGlass {
    /// Bubbles: a see-through lens, lit from the top left, with a soft blue edge at the bottom right and a shine. For
    /// circles only: the shine and Obsidian's crescent are placed on a circle.
    case bubble
    /// Chips, the day strip's pills, the reminders tray, the action bar, the tab bar and round buttons on the sky.
    case chip
    /// Sheets: frosted, floating.
    case sheet

    /// The sheet glass's tint over its frosting, at its top and its bottom. Dark is Obsidian: the same black one step
    /// lighter (0x121319); `NudgeSheet`'s footer uses its bottom one, so its backing is the sheet's own colour. Light
    /// sheets use the system's own glass (2026-12-15); the light tint is only for this recipe drawn by hand (the
    /// tokens gallery).
    static func sheetTint(dark: Bool) -> (top: Color, bottom: Color) {
        dark
            ? (Color(hex: 0x121319).opacity(0.97), Color(hex: 0x121319).opacity(0.97))
            : (.white.opacity(0.75), .white.opacity(0.62))
    }

    /// The chat's page's tint over its blur, at its top and its bottom (`NudgeChatPage`). The blur adds some white or
    /// grey of its own: together they are the approved picture's colour.
    static func chatTint(dark: Bool) -> (top: Color, bottom: Color) {
        dark
            ? (Color(hex: 0x14161F).opacity(0.7), Color(hex: 0x14161F).opacity(0.7))
            : (.white.opacity(0.42), .white.opacity(0.36))
    }
}

extension View {
    /// Puts `glass` behind this view, in `shape`.
    public func nudgeGlass(_ glass: NudgeGlass, in shape: some InsettableShape) -> some View {
        modifier(NudgeGlassModifier(glass: glass, shape: shape))
    }

    /// The app's frame's glass (spec 009): the menu, the tabs, the action bar, the reminders and search buttons and the
    /// docked box. Real Liquid Glass that flexes under a finger, so pieces sharing a `GlassEffectContainer` morph into
    /// each other. Over the soft page it gets a faint grey tint and a hairline rim, so it still reads as glass on a pale
    /// page; Obsidian keeps the hairline. On the chat's hazy glass it's clear, with a bright edge and a soft blue shadow
    /// (`nudgeOnGlass`). With Reduce Transparency, solid paper with a hairline. `shown`: off while the view wears
    /// something else, so it stays the same view (the docked box as a card's editor).
    public func nudgeChromeGlass(
        in shape: some Shape, onSoftPage: Bool, interactive: Bool = true, shown: Bool = true
    ) -> some View {
        modifier(ChromeGlassModifier(shape: shape, onSoftPage: onSoftPage, interactive: interactive, shown: shown))
    }

    /// The soft shadow under the bottom's glass group (spec 009): black 10% over the soft page, 5% over Today's sky.
    public func nudgeChromeShadow(onSoftPage: Bool) -> some View {
        shadow(color: .black.opacity(onSoftPage ? 0.1 : 0.05), radius: 14, y: 4)
    }

    /// Fades these words out while the chat's hazy glass is over them (spec 010, "Where it lives"): behind the messages
    /// they'd be dark smudges.
    public func nudgeFadesUnderGlass() -> some View {
        modifier(FadesUnderGlass())
    }
}

private struct FadesUnderGlass: ViewModifier {
    @Environment(\.nudgeUnderGlass) private var underGlass

    func body(content: Content) -> some View {
        content.opacity(underGlass ? 0 : 1)
    }
}

extension EnvironmentValues {
    /// Off while something covers the glass: it lights up under a finger even with another view in between.
    @Entry public var nudgeGlassReacts = true
    /// Bubbles wear a picture of their glass instead of drawing it live: for a board where they move all the time.
    @Entry public var nudgeGlassAsPicture = false
    /// This is on the chat's hazy glass (`NudgeChatPage`).
    @Entry public var nudgeOnGlass = false
    /// The chat's hazy glass is over this (`nudgeFadesUnderGlass`).
    @Entry public var nudgeUnderGlass = false
}

private struct ChromeGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let onSoftPage: Bool
    let interactive: Bool
    let shown: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nudgeGlassReacts) private var reacts
    @Environment(\.nudgeOnGlass) private var onGlass

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let grey = onSoftPage && !dark && !onGlass
        let tinted = grey ? Glass.regular.tint(Color(white: 0.5).opacity(0.12)) : Glass.regular
        let glass = interactive && reacts ? tinted.interactive() : tinted
        content
            .background(reduceTransparency && shown ? NudgeColor.paper : .clear, in: shape)
            .glassEffect(reduceTransparency || !shown ? .identity : glass, in: shape)
            // Unseen rather than gone while it isn't shown: taken out as the box changes size, they stayed behind.
            .overlay {
                shape.stroke(rim(dark: dark), lineWidth: onGlass ? 1 : 0.75).opacity(shown ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .background {
                if onGlass, !dark {
                    OutsideShadow(shape: shape, color: Color(hex: 0x2A4A7A).opacity(0.15), radius: 8, y: 6)
                        .opacity(shown ? 1 : 0)
                }
            }
    }

    private func rim(dark: Bool) -> AnyShapeStyle {
        if onGlass {
            let shine = dark ? [0.4, 0.12, 0.25] : [0.95, 0.2, 0.6]
            return AnyShapeStyle(
                LinearGradient(
                    colors: shine.map { .white.opacity($0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        if dark { return AnyShapeStyle(.white.opacity(0.12)) }
        return AnyShapeStyle(NudgeColor.ink.opacity(onSoftPage || reduceTransparency ? 0.08 : 0))
    }
}

/// The recipe behind the view, and for light chips iOS 26's Liquid Glass on the view itself, as the prototype does it
/// (`.glassEffect(.regular)` and nothing else: bright, clean glass with the system's own rim and highlight). Not
/// `.interactive()`: several chips (the streak, the day pills) aren't buttons, and glass that flexes under a finger says
/// they are. With Reduce Transparency on, a solid fill instead, so words never sit on a moving background. One view
/// tree either way, so switching modes never pops the fill.
private struct NudgeGlassModifier<S: InsettableShape>: ViewModifier {
    let glass: NudgeGlass
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let liquid = glass == .chip && !dark && !reduceTransparency
        content
            .background { GlassBackground(glass: glass, shape: shape) }
            .glassEffect(liquid ? .regular : .identity, in: shape)
            .background(reduceTransparency ? solid(dark: dark) : .clear, in: shape)
    }

    /// Obsidian's chips and the sheets already turn solid through their material.
    private func solid(dark: Bool) -> Color {
        switch (glass, dark) {
        case (.bubble, true): Color(hex: 0x121319)
        case (.bubble, false): Color(hex: 0xE6F0FB)
        // White, so the chip stands off the pale sky; GlassBackground adds a hairline.
        case (.chip, false): NudgeColor.paper
        case (.chip, true), (.sheet, _): .clear
        }
    }
}

private struct GlassBackground<S: InsettableShape>: View {
    let glass: NudgeGlass
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nudgeGlassAsPicture) private var asPicture

    var body: some View {
        let dark = scheme == .dark
        switch glass {
        case .bubble:
            if asPicture {
                BubbleGlassPicture(dark: dark)
            } else {
                BubbleGlass(shape: shape, dark: dark)
            }
        case .chip:
            if dark {
                // Obsidian: a flat 5% white wash and a hairline.
                shape.fill(.white.opacity(0.05))
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
            } else {
                // Light: the Liquid Glass alone (see NudgeGlassModifier). A white wash or frosting under it is what
                // made the chips grey and matte. With Reduce Transparency, a hairline round the solid white instead.
                shape.strokeBorder(NudgeColor.ink.opacity(reduceTransparency ? 0.12 : 0), lineWidth: 1)
            }
        case .sheet:
            // Dark is Obsidian, with a hairline.
            let tint = NudgeGlass.sheetTint(dark: dark)
            shape
                .fill(LinearGradient(colors: [tint.top, tint.bottom], startPoint: .top, endPoint: .bottom))
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(dark ? 0.12 : 0.7), lineWidth: 1))
                .background(
                    OutsideShadow(
                        shape: shape, color: dark ? .black.opacity(0.7) : Color(hex: 0x1C2742).opacity(0.12),
                        radius: 15, y: 8))
        }
    }
}

/// The bubble's glass itself, drawn live.
private struct BubbleGlass<S: InsettableShape>: View {
    let shape: S
    let dark: Bool
    /// Off for the picture of the glass, which has them drawn on top.
    var lines = true

    var body: some View {
        if dark {
            // Obsidian: clear glass you can barely see, a hairline rim lit on one side, a thin crescent of light at
            // the top left, a deep shadow. No frosting: it greys the glass on black.
            shape
                .fill(
                    EllipticalGradient(
                        stops: [
                            .init(color: .white.opacity(0.11), location: 0),
                            .init(color: .white.opacity(0.024), location: 0.6),
                            .init(color: .white.opacity(0.063), location: 1),
                        ],
                        center: UnitPoint(x: 0.3, y: 0.24), startRadiusFraction: 0, endRadiusFraction: 0.83
                    )
                    .shadow(.inner(color: .white.opacity(0.18), radius: 2, x: 4, y: 6))
                )
                .overlay { if lines { ObsidianLines(shape: shape) } }
                .background(OutsideShadow(shape: shape, color: .black.opacity(0.7), radius: 15, y: 14))
        } else {
            PrototypeBubble(shape: shape)
                .background(OutsideShadow(shape: shape, color: Color(hex: 0x295999).opacity(0.18), radius: 18, y: 14))
        }
    }
}

/// Obsidian's thin lines: the crescent of light and the rim. Cheap to draw, and soft at the edges once a picture of them
/// is resized.
private struct ObsidianLines<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        ObsidianSpecular().clipShape(shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 1))
    }

    /// Obsidian's bubble rim: faint at the top left, catching the light at the bottom right.
    private var rim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.08), location: 0),
                .init(color: .white.opacity(0.18), location: 0.5),
                .init(color: .white.opacity(0.65), location: 1),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The same glass as one picture, made once for every few sizes and drawn a little smaller to fit, with the dark one's
/// thin lines drawn live on top: the live glass's blurs and inner shadows were redrawn on every frame a bubble moved,
/// more than half of the time Today took to draw one.
private struct BubbleGlassPicture: View {
    let dark: Bool
    @Environment(\.displayScale) private var displayScale

    /// Room round the circle for its shadow.
    private static let room: CGFloat = 70
    /// A bubble changing size passes through many: it uses one of these, not a new picture on every frame.
    private static let step: CGFloat = 8
    /// Kept while there's memory for them, up to 48 MB; one that's gone is made again.
    private static let made: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 << 20
        return cache
    }()

    var body: some View {
        Circle().fill(.clear)
            .overlay { if dark { ObsidianLines(shape: Circle()) } }
            .background {
                GeometryReader { geo in
                    let side = geo.size.width
                    let made = (side / Self.step).rounded(.up) * Self.step
                    if let picture = Self.picture(side: made, dark: dark, scale: displayScale) {
                        let fit = side / made
                        Image(uiImage: picture).resizable()
                            .frame(width: picture.size.width * fit, height: picture.size.height * fit)
                            .offset(x: -Self.room * fit, y: -Self.room * fit)
                    } else {
                        BubbleGlass(shape: Circle(), dark: dark, lines: false)
                    }
                }
            }
            .allowsHitTesting(false)
    }

    private static func picture(side: CGFloat, dark: Bool, scale: CGFloat) -> UIImage? {
        guard side > 0 else { return nil }
        let key = "\(side) \(dark) \(scale)" as NSString
        if let picture = made.object(forKey: key) { return picture }
        let renderer = ImageRenderer(
            content: BubbleGlass(shape: Circle(), dark: dark, lines: false).frame(width: side, height: side).padding(
                room))
        renderer.scale = scale
        // Drawn here and now: `uiImage` can hand back a picture that is still to be drawn, and one that came out blank
        // would be kept, leaving every bubble this size without its glass.
        var drawn: UIImage?
        renderer.render(rasterizationScale: scale) { size, draw in
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.preferredRange = .standard
            drawn = UIGraphicsImageRenderer(size: size, format: format).image { bitmap in
                // SwiftUI draws with y going up, a bitmap with y going down.
                bitmap.cgContext.translateBy(x: 0, y: size.height)
                bitmap.cgContext.scaleBy(x: 1, y: -1)
                draw(bitmap.cgContext)
            }
        }
        guard let picture = drawn else { return nil }
        let pixels = picture.size.width * picture.size.height * scale * scale
        made.setObject(picture, forKey: key, cost: Int(pixels) * 4)
        return picture
    }
}

/// A drop shadow drawn only outside `shape`, so it never shows through the translucent glass above it.
private struct OutsideShadow<S: Shape>: View {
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

/// The light bubble, as clear as the motion prototype's ("the board's drawn glass"): no frosting, so the sky and its
/// circles show through. Its whites are weaker than the prototype's numbers, because the prototype's shadow also
/// darkens the inside of the bubble and ours is outside only. A faint white body, a white-to-blue radial lit from the
/// top left, a white inner light at the top left and a blue inner shade at the bottom right, a thin bright rim, and a
/// shine at the top left.
private struct PrototypeBubble<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                shape.fill(.white.opacity(0.1))
                shape.fill(
                    RadialGradient(
                        stops: [
                            .init(color: .white.opacity(0.55), location: 0),
                            .init(color: .white.opacity(0.12), location: 0.55),
                            .init(color: Color(hex: 0xCFE3FA).opacity(0.2), location: 1),
                        ],
                        center: UnitPoint(x: 0.3, y: 0.24), startRadius: 0, endRadius: size * 0.78
                    )
                    .shadow(.inner(color: .white.opacity(0.9), radius: 5, x: 4, y: 6))
                    .shadow(.inner(color: Color(hex: 0x5E9BE0).opacity(0.3), radius: 8, x: -6, y: -9))
                )
                // A 1 pt line on the edge, half of it cut off by the clip, as in the prototype.
                shape.stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.95), .white.opacity(0.2), .white.opacity(0.6)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
                Ellipse().fill(.white.opacity(0.9))
                    .frame(width: size * 0.27, height: size * 0.19)
                    .blur(radius: 1.5)
                    .offset(x: -size * 0.19, y: -size * 0.39)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(shape)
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

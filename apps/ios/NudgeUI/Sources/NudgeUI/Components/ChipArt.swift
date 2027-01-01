import SwiftUI

// The header chips' living art, ported from the motion prototype (`LivingFlame` and `GlowStar` in Pieces.swift) at
// rest: the flame sways and its glow breathes, the star glows and a small sparkle glints on it now and then. The art is
// the drawn flame and star decided 2026-11-27 (docs/history.md). The streak's moments (wisps, the swell, the evening
// pulse, the at-risk flame) come with the streak feature. With Reduce Motion on, both stand still.

/// The streak flame: one drawn shape whose colour marks the streak (spec F7): a smaller starter flame for days 0 to 6,
/// orange from 7, gold from 30, blue from 100, violet from 365, with a hot core that flickers inside it.
///
/// While someone is late it burns lower and paler and gutters (`LateFlame`). At 0 (no streak yet, or just lost) the flame
/// is faded and still, with no glow.
public struct StreakFlame: View {
    let days: Int
    let daysLate: Int
    let grey: Bool
    @ScaledMetric private var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown
    @Environment(\.artMoment) private var moment

    /// - Parameters:
    ///   - size: at the standard text size; it grows and shrinks with the chip's number.
    ///   - daysLate: how many days it has been paused, 1 or 2; 0 when nobody is late.
    ///   - grey: out (`FlameState`): all grey and still, with no glow, and full size even at 0.
    public init(days: Int, size: CGFloat = 20, daysLate: Int = 0, grey: Bool = false) {
        self.days = days
        self.daysLate = daysLate
        self.grey = grey
        _size = ScaledMetric(wrappedValue: size, relativeTo: .callout)
    }

    public var body: some View {
        let tier = Tier(days: days, grey: grey)
        let late = LateFlame(daysLate: Double(grey ? 0 : daysLate))
        let still = reduceMotion || !shown || days == 0 || grey
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let time = still ? 0 : moment ?? timeline.date.timeIntervalSinceReferenceDate
            let sway = noise(time, 3.1, 7.7, 13.3)
            let stretch = noise(time, 5.3, 11.9, 17.1)
            let core = noise(time + 4, 6.7, 9.3, 15.7)
            let low = still ? 0 : late.gutter(at: time)
            FlameArt(
                tier: tier, size: size, core: CGSize(width: 1 - 0.1 * core, height: 1 + 0.18 * core - 0.4 * low),
                lean: 7 * core
            )
            .scaleEffect(x: 1 - 0.07 * stretch, y: 1 + 0.12 * stretch, anchor: .bottom)
            .rotationEffect(.degrees(5 * sway), anchor: .bottom)
            .modifier(BurningLow(late: late, low: low))
            .shadow(
                color: tier.glow.opacity(days == 0 || grey ? 0 : (0.5 + 0.2 * stretch) * late.glow * (1 - low)),
                radius: size * (0.22 + 0.08 * stretch))
        }
        .saturation(grey ? 0 : days == 0 ? 0.2 : 1)
        .opacity(days == 0 && !grey ? 0.5 : 1)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    enum Tier: Equatable {
        case starter, orange, gold, blue, violet

        init(days: Int) {
            self = days >= 365 ? .violet : days >= 100 ? .blue : days >= 30 ? .gold : days >= 7 ? .orange : .starter
        }

        /// A grey flame is full size even at 0.
        init(days: Int, grey: Bool) { self = grey && days < 7 ? .orange : Tier(days: days) }

        var image: String {
            switch self {
            case .starter: "flame-starter"
            case .orange: "flame-orange"
            case .gold: "flame-gold"
            case .blue: "flame-blue"
            case .violet: "flame-violet"
            }
        }

        /// The glow round the flame, in the flame's own colour.
        var glow: Color {
            switch self {
            case .starter, .orange: Color(hex: 0xFF801F)
            case .gold: Color(hex: 0xFFBD33)
            case .blue: Color(hex: 0x33BDFF)
            case .violet: Color(hex: 0xCC5CFF)
            }
        }

        /// How tall the flame stands in its frame: the starter is the small one.
        var height: Double { self == .starter ? 0.74 : 1 }
        var whiteCore: Bool { self == .blue || self == .violet }
    }
}

/// The flame's drawing: its colour's shape with the hot core sitting low inside it, scaled to the colour's height.
struct FlameArt: View {
    let tier: StreakFlame.Tier
    let size: CGFloat
    /// The core's stretch, and its lean in degrees, both from its foot.
    let core: CGSize
    let lean: Double

    var body: some View {
        let k = tier.height
        ZStack {
            Image(tier.image, bundle: .module).resizable()
            Image("flame-core", bundle: .module).resizable()
                // The core art is cream: inside a blue or violet flame it is whitened so it reads white-hot.
                .saturation(tier.whiteCore ? 0.1 : 1)
                .brightness(tier.whiteCore ? 0.12 : 0)
                .frame(width: size * 0.44 * k, height: size * 0.44 * k)
                .scaleEffect(core, anchor: .bottom)
                .rotationEffect(.degrees(lean), anchor: .bottom)
                .offset(y: size * (0.48 - 0.333 * k))
        }
        .frame(width: size, height: size)
    }
}

/// The star, wherever stars show (Tim, 2026-12-13: "The star should look the same everywhere"): the drawn rainbow
/// star, still. The header's chip glows it (`GlowingStar`); a line of words holds it (`RainbowStar.words`).
public struct RainbowStar: View {
    @ScaledMetric private var scaled: CGFloat
    private let size: CGFloat
    private let scales: Bool

    /// - Parameters:
    ///   - size: at the standard text size.
    ///   - relativeTo: the text it sits beside, so the star grows and shrinks with it; nil keeps `size` as it is
    ///     (for a size already scaled, or a celebration drawn at a set size).
    public init(size: CGFloat, relativeTo style: Font.TextStyle? = .body) {
        self.size = size
        scales = style != nil
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: style ?? .body)
    }

    public var body: some View {
        let side = scales ? scaled : size
        Image("star", bundle: .module).resizable().frame(width: side, height: side).accessibilityHidden(true)
    }

    /// The star as an image a `Text` can hold, `size` points square, so it wraps with the words around it.
    /// Text draws an image at its own size, so this one is drawn at the size asked for.
    @MainActor static func inline(size: CGFloat) -> Image {
        guard let art = UIImage(named: "star", in: .module, with: nil) else { return Image(systemName: "star.fill") }
        let side = CGSize(width: size, height: size)
        let drawn = UIGraphicsImageRenderer(size: side).image { _ in art.draw(in: CGRect(origin: .zero, size: side)) }
        return Image(uiImage: drawn).renderingMode(.original)
    }

    /// The star inside a line of words. Text sits an image on the baseline; lowered so the star centres on the words'
    /// capitals.
    @MainActor public static func words(size: CGFloat) -> Text {
        Text(inline(size: size)).baselineOffset(-size * 0.16)
    }
}

/// The points star in the header's chip: the rainbow star, always glowing, with one small sparkle glinting at its tip
/// every few seconds.
public struct GlowingStar: View {
    @ScaledMetric private var size: CGFloat
    let boostedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown
    @Environment(\.artMoment) private var moment

    /// - Parameters:
    ///   - size: at the standard text size; it grows and shrinks with the chip's number.
    ///   - boostedAt: when stars last landed on it: it glows brighter, grows a little and three sparkles twinkle at its
    ///     tips, then it settles over about a second (the motion prototype's).
    public init(size: CGFloat = 20, boostedAt: Date? = nil) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .callout)
        self.boostedAt = boostedAt
    }

    public var body: some View {
        // Hidden under another tab it holds still where it is, so coming back doesn't jump.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !shown)) { timeline in
            let time = reduceMotion ? 0 : moment ?? timeline.date.timeIntervalSinceReferenceDate
            let breathe = 0.5 + 0.5 * sin(time * 1.7)
            // A glint for half a second every 3.4 s; held mostly lit (0.8, as in the prototype) when nothing moves.
            let cycle = time.truncatingRemainder(dividingBy: 3.4)
            let glint = reduceMotion ? 0.8 : (cycle < 0.5 ? sin(cycle / 0.5 * .pi) : 0)
            // Up over 0.15 s as a star lands, then down over 1.2 s.
            let since = boostedAt.map { timeline.date.timeIntervalSince($0) } ?? 99
            let boost = reduceMotion ? 0 : (since < 0.15 ? max(since, 0) / 0.15 : max(0, 1 - (since - 0.15) / 1.2))
            ZStack {
                RainbowStar(size: size, relativeTo: nil)
                    .scaleEffect(1 + 0.03 * breathe + 0.16 * boost)
                    .shadow(
                        color: Color(hex: 0xFF73BF).opacity(min(1, 0.35 + 0.25 * breathe + 0.45 * boost)),
                        radius: size * (0.18 + 0.1 * breathe + 0.35 * boost)
                    )
                    .shadow(
                        color: Color(hex: 0xFFC73D).opacity(min(1, 0.35 + 0.35 * boost)),
                        radius: size * (0.1 + 0.2 * boost))
                sparkle(glint, x: 0.36, y: -0.36)
                if boost > 0 {
                    sparkle(boost * (0.7 + 0.3 * sin(time * 20)), x: -0.42, y: -0.1)
                    sparkle(boost * (0.7 + 0.3 * sin(time * 17 + 1)), x: 0.3, y: 0.38)
                    sparkle(boost * (0.7 + 0.3 * sin(time * 23 + 2)), x: 0.02, y: -0.5)
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }

    private func sparkle(_ k: Double, x: Double, y: Double) -> some View {
        Image(systemName: "sparkle")
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .white, radius: 3)
            .scaleEffect(0.3 + 0.9 * k)
            .opacity(k)
            .offset(x: size * x, y: size * y)
    }
}

extension EnvironmentValues {
    /// The moment the flame and the star are drawn at, for the snapshot tests; nil, as in the app, they move with the
    /// clock.
    @Entry var artMoment: TimeInterval?
}

/// Layered sines: a smooth, never-repeating wobble between about -1 and 1.
private func noise(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
    sin(t * a) * 0.5 + sin(t * b + 1.3) * 0.3 + sin(t * c + 2.1) * 0.2
}

#Preview("Flame by streak, and the star") {
    HStack(spacing: NudgeSpace.l) {
        ForEach([0, 7, 30, 100, 365], id: \.self) { days in StreakFlame(days: days, size: 32) }
        GlowingStar(size: 32)
    }
    .padding()
    .background(NudgeColor.sky)
}

#Preview("The chips at the largest text size") {
    HStack(spacing: NudgeSpace.s) {
        Chip(text: "41", label: "41 day flame") { StreakFlame(days: 41) }
        Chip(text: "45", label: "45 stars") { GlowingStar() }
    }
    .padding()
    .background(NudgeColor.sky)
    .environment(\.dynamicTypeSize, .accessibility3)
}

extension Image {
    /// Praying hands, which Apple has no symbol for: "folded_hands" from Google's Material Symbols (Apache 2.0).
    static let foldedHands = "folded-hands"

    /// One of Apple's symbols by name, or `foldedHands`.
    public init(symbol name: String) {
        self = name == Self.foldedHands ? Image(name, bundle: .module) : Image(systemName: name)
    }

    /// A promise's mark, the handshake on its bubble, in the colour of the words beside it.
    public static var promiseMark: Image { Image("stamp-handshake", bundle: .module) }

    /// Nudge's alien, standing, sharp up to 200 pt tall (the first setup, specs/019-first-setup).
    public static var nudgeStanding: Image { Image("nudge-alien-big", bundle: .module) }
}

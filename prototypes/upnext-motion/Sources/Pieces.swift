import SwiftUI
import QuartzCore

// MARK: Background: one layer behind the whole screen, never clipped (F3)

struct Backdrop: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.61, green: 0.78, blue: 0.95), Color(red: 0.84, green: 0.91, blue: 0.97), .white],
                    startPoint: .top, endPoint: .bottom)
                ForEach(Array(Self.circles.enumerated()), id: \.offset) { _, c in
                    Circle()
                        .fill(.white.opacity(0.12))
                        .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 1))
                        .frame(width: c.size, height: c.size)
                        .position(x: geo.size.width * c.x, y: geo.size.height * c.y)
                }
            }
        }
        .ignoresSafeArea()
    }

    private static let circles: [(x: Double, y: Double, size: Double)] = [
        (0.85, 0.08, 340), (0.05, 0.3, 300), (0.9, 0.55, 320), (0.15, 0.82, 260),
    ]
}

// MARK: Header: date on its own line, title and chips on one row (header fix 1)

struct Header: View {
    let openCount: Int
    let stars: Int
    let flameKick: Bool
    let evening: Bool
    let reduceMotion: Bool
    let flickerScale: Double
    let flickerAngle: Double
    let streakBurst: StreakBurst?
    let starBoostAt: Date?
    let t: Tuning
    let onSettings: () -> Void
    let onStarChip: (CGRect) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("THU, NOV 26 · \(openCount) FOR TODAY")
                .font(.system(size: 12, weight: .bold)).kerning(1.2)
                .foregroundStyle(Palette.label)
            HStack {
                Text("Up Next")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(Palette.ink)
                Spacer()
                HStack(spacing: 8) {
                    chip {
                        Pulse(on: evening && !reduceMotion) {
                            HStack(spacing: 5) {
                                LivingFlame(days: t.streakDays, still: reduceMotion, atRisk: evening,
                                            perfectMonth: t.perfectMonth, burst: streakBurst, t: t)
                                Text("\(t.streakDays)").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                                    .contentTransition(.numericText())
                            }
                        }
                        // Passes left this month: blue with 2 or 1, grey with 0.
                        ZStack {
                            Image(systemName: "shield").font(.system(size: 15, weight: .semibold))
                            Text("\(t.passesLeft)").font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(t.passesLeft > 0 ? Color(red: 0.2, green: 0.5, blue: 0.95) : Palette.inkSoft.opacity(0.7))
                    }
                    chip {
                        GlowStar(still: reduceMotion, boostAt: starBoostAt, t: t)
                        Text(stars >= 10_000 ? String(format: "%.1fk", Double(stars) / 1000) : "\(stars)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText())
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onStarChip($0) }
                    Button(action: onSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 42, height: 42)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                }
                .foregroundStyle(Palette.ink)
            }
        }
        .padding(.horizontal, 22)
    }

    private func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5, content: content)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 42)
            .glassEffect(.regular.interactive(), in: Capsule())
    }
}

// MARK: Streak flame, points star, evening pulse (F7)

/// The flame's colour marks the streak: starter for days 0–6, orange from 7, gold from 30, blue from 100, violet from 365.
enum FlameTier: Equatable {
    case starter, orange, gold, blue, violet

    init(days: Int) {
        self = days >= 365 ? .violet : days >= 100 ? .blue : days >= 30 ? .gold : days >= 7 ? .orange : .starter
    }

    var image: String {
        switch self {
        case .starter: "flame-starter"
        case .orange: "flame-orange"
        case .gold: "flame-gold"
        case .blue: "flame-blue"
        case .violet: "flame-violet"
        }
    }

    var glow: Color {
        switch self {
        case .starter, .orange: Color(red: 1, green: 0.5, blue: 0.12)
        case .gold: Color(red: 1, green: 0.74, blue: 0.2)
        case .blue: Color(red: 0.2, green: 0.74, blue: 1)
        case .violet: Color(red: 0.8, green: 0.36, blue: 1)
        }
    }

    /// How tall the flame stands in its frame: the starter is the small one.
    var height: Double { self == .starter ? 0.74 : 1 }

    /// The core art is cream: inside a blue or violet flame it is whitened so it reads white-hot.
    var whiteCore: Bool { self == .blue || self == .violet }
}

/// Days that get the bigger moment: 3, 7, 14, 30, 50, 100, 200, 365, then every 100.
enum Milestone {
    static let early = [3, 7, 14, 30, 50, 100, 200, 365]
    static func isMilestone(_ days: Int) -> Bool { early.contains(days) || (days > 365 && days % 100 == 0) }
    static func next(after days: Int) -> Int { early.first { $0 > days } ?? (days / 100 + 1) * 100 }
}

/// One "streak goes up" moment. `saved`: the last thing that cost a strike tonight is done (3 wisps).
/// `newDay`: the first open after the streak went up (a small hop). `milestone`: the bigger one (4 wisps),
/// which also grows the flame into its new colour when the milestone changes it (day 7: starter to orange).
struct StreakBurst: Equatable {
    enum Kind { case saved, newDay, milestone }
    let kind: Kind
    let from: FlameTier
    let start: Date

    var wisps: Int { kind == .milestone ? 4 : kind == .saved ? 3 : 1 }
    var duration: Double { kind == .newDay ? 0.8 : kind == .milestone ? 1.7 : 1.3 }
    /// How much of the swell and hop this moment gets.
    var strength: Double { kind == .newDay ? 0.45 : kind == .milestone ? 1.25 : 1 }
}

private func noise(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
    sin(t * a) * 0.5 + sin(t * b + 1.3) * 0.3 + sin(t * c + 2.1) * 0.2
}

/// 0 at `a`, 1 at `b`, eased.
private func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
    let k = min(max((x - a) / (b - a), 0), 1)
    return k * k * (3 - 2 * k)
}

/// The streak flame: the drawn flame for its tier with a hot core, swaying and stretching on layered noise,
/// a glow that breathes, a white-gold ring for a perfect month, and thin wisps that rise off it.
struct LivingFlame: View {
    let days: Int
    let still: Bool
    let atRisk: Bool
    let perfectMonth: Bool
    let burst: StreakBurst?
    let t: Tuning
    var size: CGFloat = 20

    var body: some View {
        let tier = FlameTier(days: days)
        TimelineView(.animation(paused: still)) { tl in
            // Wrapped so the noise stays precise.
            let time = still ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            let sway = noise(time, 3.1, 7.7, 13.3)
            let stretch = noise(time, 5.3, 11.9, 17.1)
            let core = noise(time + 4, 6.7, 9.3, 15.7)
            let p = burst.map { min(1, max(0, tl.date.timeIntervalSince($0.start) / $0.duration)) } ?? 1
            // Swells up fast, settles slower; leans side to side as it jumps.
            let swell = still ? 0 : (burst?.strength ?? 0) * smooth(p, 0, 0.22) * (1 - smooth(p, 0.35, 1))
            let lean = still ? 0 : sin(p * .pi * 3) * (1 - p) * (burst?.strength ?? 0)
            let changing = burst.map { $0.from != tier } ?? false
            let grow = changing ? smooth(p, 0.12, 0.42) : 1

            ZStack {
                if perfectMonth { ring }
                ZStack {
                    if changing, let from = burst?.from, grow < 1 {
                        flame(from, coreNoise: core).opacity(1 - grow)
                    }
                    flame(tier, coreNoise: core).opacity(grow)
                }
                .frame(width: size, height: size)
                .scaleEffect(x: (1 - 0.07 * stretch) * (1 + (t.streakSwell - 1) * 0.55 * swell),
                             y: (1 + 0.12 * stretch) * (1 + (t.streakSwell - 1) * swell), anchor: .bottom)
                .rotationEffect(.degrees(5 * sway + 9 * lean), anchor: .bottom)
                .offset(y: -t.streakHop * swell)
                .shadow(color: tier.glow.opacity(0.5 + 0.2 * stretch + 0.35 * swell), radius: size * (0.22 + 0.08 * stretch + 0.4 * swell))
                if !still { wisps(tier, time: time, burst: burst, p: p) }
            }
            .frame(width: size * (perfectMonth ? 1.3 : 1), height: size)
        }
    }

    /// The flame art with its core sitting low inside it, scaled to the tier's height.
    private func flame(_ tier: FlameTier, coreNoise: Double) -> some View {
        let k = tier.height
        return ZStack {
            Image(atRisk && still ? "flame-at-risk" : tier.image).resizable()
            Image("flame-core").resizable()
                .saturation(tier.whiteCore ? 0.1 : 1)
                .brightness(tier.whiteCore ? 0.12 : 0)
                .frame(width: size * 0.44 * k, height: size * 0.44 * k)
                .scaleEffect(x: 1 - 0.1 * coreNoise, y: 1 + 0.18 * coreNoise, anchor: .bottom)
                .rotationEffect(.degrees(7 * coreNoise), anchor: .bottom)
                .offset(y: size * (0.48 - 0.333 * k))
        }
    }

    /// Perfect month: a thin white-gold ring behind the flame, whatever its colour.
    private var ring: some View {
        Circle()
            .strokeBorder(LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.88), Color(red: 1, green: 0.8, blue: 0.38)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: max(1.5, size * 0.08))
            .frame(width: size * 1.3, height: size * 1.3)
            .shadow(color: Color(red: 1, green: 0.8, blue: 0.3).opacity(0.75), radius: size * 0.15)
    }

    /// Thin wisps that rise off the tip and fade: a few in a moment, two drifting up all the time in a perfect month.
    @ViewBuilder
    private func wisps(_ tier: FlameTier, time: Double, burst: StreakBurst?, p: Double) -> some View {
        let sides: [Double] = [-0.22, 0.24, -0.04, 0.34]
        if let burst {
            ForEach(0..<burst.wisps, id: \.self) { i in
                let q = smooth(p, 0.12 + Double(i) * 0.08, 0.85 + Double(i) * 0.04)
                if q > 0 && q < 1 { wisp(tier, q: q, side: sides[i % 4], seed: Double(i)) }
            }
        } else if perfectMonth {
            ForEach(0..<2, id: \.self) { i in
                let q = (time / 2.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                wisp(tier, q: q, side: sides[i], seed: Double(i)).opacity(0.75)
            }
        }
    }

    private func wisp(_ tier: FlameTier, q: Double, side: Double, seed: Double) -> some View {
        Wisp()
            .fill(LinearGradient(colors: [tier.glow.opacity(0.95), tier.glow.opacity(0.35)], startPoint: .bottom, endPoint: .top))
            .frame(width: t.wispWidth * 2.2, height: size * 0.55)
            .rotationEffect(.degrees(side * 40 + 10 * sin(q * 4 + seed)))
            .offset(x: size * side + size * 0.08 * sin(q * 5 + seed * 2), y: -size * 0.35 - t.wispRise * q)
            .opacity(sin(q * .pi))
            .scaleEffect(1.1 - 0.4 * q)
    }
}

/// A thin, tapered, curling sliver, thickest a third of the way up and fading to points at both ends.
struct Wisp: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let base = CGPoint(x: r.midX, y: r.maxY), tip = CGPoint(x: r.midX + r.width * 0.3, y: r.minY)
        p.move(to: base)
        p.addCurve(to: tip, control1: CGPoint(x: r.minX - r.width * 0.6, y: r.maxY - r.height * 0.4),
                   control2: CGPoint(x: r.midX + r.width * 0.2, y: r.minY + r.height * 0.35))
        p.addCurve(to: base, control1: CGPoint(x: r.maxX + r.width * 0.5, y: r.minY + r.height * 0.4),
                   control2: CGPoint(x: r.maxX + r.width * 0.2, y: r.maxY - r.height * 0.35))
        p.closeSubpath()
        return p
    }
}

/// The points star (the drawn art), always glowing, with one small sparkle twinkling now and then.
/// When stars land it glows brighter, grows a little and three sparkles twinkle at its tips, then it settles;
/// kept your word does the same again on its second beat.
struct GlowStar: View {
    let still: Bool
    let boostAt: Date?
    let t: Tuning
    var size: CGFloat = 20

    var body: some View {
        TimelineView(.animation(paused: still)) { tl in
            let time = still ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            let breathe = 0.5 + 0.5 * sin(time * 1.7)
            let cycle = time.truncatingRemainder(dividingBy: 3.4)
            let glint = still ? 0.8 : (cycle < 0.5 ? sin(cycle / 0.5 * .pi) : 0)
            let e = boostAt.map { tl.date.timeIntervalSince($0) } ?? 99
            let boost = e < 0.15 ? e / 0.15 : max(0, 1 - (e - 0.15) / 1.2)
            ZStack {
                Image("star").resizable()
                    .frame(width: size, height: size)
                    .scaleEffect(1 + 0.03 * breathe + (still ? 0 : 0.16 * boost))
                    .shadow(color: Color(red: 1, green: 0.45, blue: 0.75).opacity(min(1, (0.35 + 0.25 * breathe) * t.starGlow + 0.45 * boost)),
                            radius: size * (0.18 + 0.1 * breathe + 0.35 * boost))
                    .shadow(color: Color(red: 1, green: 0.78, blue: 0.24).opacity(min(1, 0.35 * t.starGlow + 0.35 * boost)),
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

/// After 6pm, while something costs a strike tonight: the flame and number fade out and back in, slowly.
struct Pulse<Content: View>: View {
    let on: Bool
    @ViewBuilder let content: Content

    var body: some View {
        TimelineView(.animation(paused: !on)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            content.opacity(on ? 0.6 + 0.4 * (0.5 + 0.5 * cos(t * 2 * .pi / 1.8)) : 1)
        }
    }
}

// MARK: Bubble

struct BubbleView: View {
    let bubble: Bubble
    let size: CGFloat
    let evening: Bool
    let look: Int

    var body: some View {
        ZStack {
            if bubble.costsStrikeTonight { timeRing }
            content
                .frame(width: size, height: size)
                .modifier(BubbleSurface(look: look, size: size))
            Image("head-\(bubble.friend)")
                .resizable().scaledToFill()
                .frame(width: size * 0.26, height: size * 0.26)
                .clipShape(Circle())
                .background(Circle().fill(.white).padding(-3))
                .offset(x: size * 0.34, y: size * 0.34)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: size * 0.02) {
            HStack(spacing: 3) {
                if bubble.costsStrikeTonight { Image(systemName: "hourglass") }
                Text(labelText)
            }
            .font(.system(size: max(8, size * 0.055), weight: .bold))
            .foregroundStyle(bubble.kind == .promise ? Palette.maroon : Palette.label)
            Text(bubble.title)
                .font(.system(size: size * 0.1, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(3)
            HStack(spacing: 3) {
                Image(systemName: "star.fill").foregroundStyle(Palette.gold)
                Text("\(bubble.stars)").foregroundStyle(Palette.maroon)
            }
            .font(.system(size: size * 0.07, weight: .bold))
        }
        .padding(size * 0.16)
    }

    private var labelText: String {
        guard bubble.costsStrikeTonight else { return bubble.label }
        return evening ? "\(bubble.label) · 3 H LEFT" : "\(bubble.label) · TODAY"
    }

    private var timeRing: some View {
        let ringSize = size + 16
        let left = evening ? 0.125 : 0.6
        return ZStack {
            Circle().stroke(Palette.maroon.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: left)
                .stroke(Palette.maroon, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: ringSize, height: ringSize)
    }
}

/// The three bubble looks to compare: 0 the board's drawn glass, 1 Apple's Liquid Glass, 2 Apple's clear glass.
struct BubbleSurface: ViewModifier {
    let look: Int
    let size: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        switch look {
        case 1: content.glassEffect(.regular.interactive(), in: Circle())
        case 2: content.glassEffect(.clear.interactive(), in: Circle())
        default: content.background(boardGlass)
        }
    }

    /// The board's recipe: a radial white-to-blue fill, a white inner light top-left, a blue inner shade
    /// bottom-right, a soft blue drop shadow, a thin bright rim and a shine.
    private var boardGlass: some View {
        ZStack {
            Circle().fill(.white.opacity(0.35))
            Circle().fill(
                RadialGradient(stops: [
                    .init(color: .white.opacity(0.72), location: 0),
                    .init(color: .white.opacity(0.28), location: 0.55),
                    .init(color: Color(red: 0.81, green: 0.89, blue: 0.98).opacity(0.2), location: 1),
                ], center: UnitPoint(x: 0.3, y: 0.24), startRadius: 0, endRadius: size * 0.78)
                .shadow(.inner(color: .white.opacity(0.9), radius: 5, x: 4, y: 6))
                .shadow(.inner(color: Color(red: 0.37, green: 0.61, blue: 0.88).opacity(0.3), radius: 8, x: -6, y: -9)))
            Circle().stroke(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.2), .white.opacity(0.6)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            Ellipse().fill(.white.opacity(0.9))
                .frame(width: size * 0.27, height: size * 0.19)
                .blur(radius: 1.5)
                .offset(x: -size * 0.19, y: -size * 0.39)
        }
        .clipShape(Circle())
        .shadow(color: Color(red: 0.16, green: 0.35, blue: 0.6).opacity(0.18), radius: 18, y: 14)
    }
}

// MARK: Drop target

/// A drop is a small pill, as on the board. Dismiss is tucked against the left edge (rounded on the right only).
/// When the held bubble is over it, the pill jumps up above the bubble and turns Nudge magenta,
/// so the word stays readable under your finger.
struct DropView: View {
    let drop: Drop
    let hovered: Bool
    let jump: CGFloat
    var tucked = false
    var ghost = false

    var body: some View {
        let left = tucked && drop.role == .aside
        let right = false
        let dark = drop.role == .aside
        HStack(spacing: 6) {
            Image(systemName: drop.icon).font(.system(size: 12, weight: .bold))
            Text(drop.title).font(.system(size: 14, weight: .bold))
        }
        .foregroundStyle(hovered ? .white : Palette.inkSoft)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: left && !hovered ? 0 : 15, bottomLeadingRadius: left && !hovered ? 0 : 15,
                                   bottomTrailingRadius: right && !hovered ? 0 : 15, topTrailingRadius: right && !hovered ? 0 : 15)
                .fill(hovered ? (dark ? Palette.ink : Palette.maroon) : (ghost ? Color.white.opacity(0.15) : Color.white.opacity(0.9))))
        .overlay(
            UnevenRoundedRectangle(topLeadingRadius: left ? 0 : 15, bottomLeadingRadius: left ? 0 : 15,
                                   bottomTrailingRadius: 15, topTrailingRadius: 15)
                .stroke(Palette.inkSoft.opacity(ghost ? 0.6 : 0), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
        .opacity(ghost ? 0.75 : 1)
        .shadow(color: hovered ? (dark ? Palette.ink.opacity(0.35) : Palette.maroon.opacity(0.45)) : .black.opacity(ghost ? 0 : 0.08), radius: hovered ? 12 : 4, y: 3)
        .scaleEffect(hovered ? 1.3 : 1, anchor: left ? .leading : (right ? .trailing : .center))
        .offset(x: hovered ? (left ? 8 : (right ? -8 : 0)) : 0, y: hovered ? -jump : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: hovered)
    }
}

// MARK: Tap for actions (the non-drag way): a menu by the bubble

/// Tapping a bubble: it stays where it is and bright, everything else dims, and this glass menu opens
/// beside it, like iOS's press-and-hold menus. The same actions as the drops, plus Edit.
struct BubbleMenu: View {
    let bubble: Bubble
    let act: (Drop) -> Void
    let edit: () -> Void

    var body: some View {
        let drops = Drop.drops(for: bubble)
        let ordered = drops.filter { $0.role == .commit } + drops.filter { $0.role == .done }
        let aside = drops.filter { $0.role == .aside }
        VStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.element) { i, d in
                if i > 0 { Divider() }
                row(d.title, d.icon, i == 0 ? Palette.maroon : Palette.ink) { act(d) }
            }
            Divider()
            row("Edit", "pencil", Palette.ink, edit)
            ForEach(aside, id: \.self) { d in
                Divider()
                row(d.title, d.icon, Palette.inkSoft) { act(d) }
            }
        }
        .padding(.vertical, 4)
        .frame(width: 250)
        .background(RoundedRectangle(cornerRadius: 18).fill(.regularMaterial))
        .shadow(color: Color(red: 0.04, green: 0.1, blue: 0.2).opacity(0.25), radius: 24, y: 12)
    }

    private func row(_ title: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 16, weight: .semibold))
                Spacer()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 16).frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: More to see

/// A small glass pill at the right edge ("6 more ›") whose arrow drifts right and back, so it's clear
/// there are more bubbles to swipe to. It goes away after the first scroll.
struct MoreHint: View {
    let count: Int
    @State private var expanded = false

    var body: some View {
        HStack(spacing: 5) {
            if expanded {
                Image(systemName: "hand.draw").font(.system(size: 12, weight: .bold))
                    .transition(.blurReplace)
            }
            Text(expanded ? "Swipe to see \(count) more" : "\(count) more")
                .font(.system(size: 13, weight: .bold))
                .contentTransition(.interpolate)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .heavy))
                .phaseAnimator([false, true]) { arrow, out in
                    arrow.offset(x: out ? 4 : -1).opacity(out ? 0.5 : 1)
                } animation: { _ in .easeInOut(duration: 0.7) }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, expanded ? 16 : 12).frame(height: expanded ? 34 : 30)
        .glassEffect(.regular, in: Capsule())
        .allowsHitTesting(false)
        .task {
            // Grows into words every few seconds (a liquid-glass stretch), then settles back.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { expanded = true }
                try? await Task.sleep(for: .seconds(2.4))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { expanded = false }
                try? await Task.sleep(for: .seconds(2.4))
            }
        }
    }
}

// MARK: Bottom: Later strip, Tell Nudge bar, tab bar (static, for the real proportions)

struct BottomBar: View {
    let showStrip: Bool

    var body: some View {
        VStack(spacing: 10) {
            if showStrip {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Later").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.ink)
                        Text("5 promises").font(.system(size: 11)).foregroundStyle(Palette.inkSoft)
                    }
                    ForEach(Array(zip(["WED", "FRI", "SAT"], ["noah", "priya", "sam"])), id: \.0) { day, f in
                        HStack(spacing: 4) {
                            Text(day).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.maroon)
                            Image("head-\(f)").resizable().scaledToFill().frame(width: 24, height: 24).clipShape(Circle())
                        }
                        .padding(.horizontal, 8).frame(height: 36)
                        .background(Capsule().fill(.white.opacity(0.55)))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).frame(height: 54)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.ink)
                        .frame(width: 50, height: 50)
                        .glassEffect(.regular.interactive(), in: Circle())
                    HStack {
                        Text("Tell Nudge anything…").font(.system(size: 15)).foregroundStyle(Palette.inkSoft)
                        Spacer()
                        Image(systemName: "mic.fill").foregroundStyle(Palette.maroon)
                    }
                    .padding(.horizontal, 18).frame(height: 50)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .transition(.opacity)
            }
            HStack {
                ForEach([("sparkles", "Up Next"), ("person.2", "Friends"), ("square.and.pencil", "Notes")], id: \.1) { icon, title in
                    VStack(spacing: 3) {
                        Image(systemName: icon).font(.system(size: 18))
                        Text(title).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(title == "Up Next" ? Palette.maroon : Palette.ink)
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 58)
            .glassEffect(.regular, in: Capsule())
        }
        .padding(.horizontal, 12)
    }
}

/// The held friend's name, pips and how it's going, at the left as on the holding screen.
struct FriendName: View {
    let friend: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Friend.name(friend))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(i < (Friend.pips[friend] ?? 3) ? Friend.pipColor(friend) : Palette.ink.opacity(0.12))
                        .frame(width: 14, height: 5)
                }
            }
            Text(Friend.status(friend))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Friend.pipColor(friend))
        }
        .fixedSize()
    }
}

// MARK: Frame rate

@MainActor final class FPSCounter: NSObject, ObservableObject {
    @Published var fps = 0
    private var link: CADisplayLink?
    private var frames = 0
    private var since: CFTimeInterval = 0

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ l: CADisplayLink) {
        if since == 0 { since = l.timestamp; return }
        frames += 1
        let elapsed = l.timestamp - since
        if elapsed >= 0.5 {
            fps = Int((Double(frames) / elapsed).rounded())
            frames = 0
            since = l.timestamp
        }
    }
}

// MARK: Tuning panel

/// The streak moments the tuning panel can play on demand.
enum StreakDemo { case saved, nextDay, nextMilestone }

struct TuningPanel: View {
    @Bindable var t: Tuning
    let onResetBubbles: () -> Void
    let onResetTuning: () -> Void
    let onAllClear: () -> Void
    let onStreak: (StreakDemo) -> Void
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Bring all bubbles back", action: onResetBubbles)
                    Button("Play the all-clear moment", action: onAllClear)
                    Button(copied ? "Copied" : "Copy these numbers") {
                        UIPasteboard.general.string = t.summary
                        copied = true
                    }
                    Button("Reset numbers to the spec's", role: .destructive, action: onResetTuning)
                }
                Section("Haptics and sound") {
                    slider("Haptic strength", $t.hapticStrength, 0.3...1.5, "×")
                    Toggle("Sound", isOn: $t.sound)
                    slider("Sound volume", $t.soundVolume, 0...1, "")
                    Toggle("Sound even when the phone is on silent", isOn: $t.soundOnSilent)
                }
                Section("Hold and drop") {
                    slider("Hold before it lifts", $t.holdDelay, 0.1...0.8, "s")
                    slider("Lift size", $t.liftScale, 1.0...1.3, "×")
                    slider("Other bubbles fade to", $t.fadeOthers, 0...0.6, "")
                    slider("Drop catches within", $t.dropRadius, 40...140, "pt")
                    slider("Spring back speed", $t.returnResponse, 0.15...0.8, "s")
                    slider("Spring back bounce", $t.returnDamping, 0.4...1.0, "")
                    slider("Lift haptic", $t.liftHaptic, 0...1, "")
                    slider("Over a drop haptic", $t.hoverHaptic, 0...1, "")
                }
                Section("Spin") {
                    slider("Finger travel per bubble", $t.spinDistance, 40...200, "pt")
                    slider("Settle speed", $t.spinResponse, 0.2...0.9, "s")
                    slider("Settle bounce (lower bounces more)", $t.spinDamping, 0.4...1.0, "")
                }
                Section("All clear") {
                    slider("Speed", $t.allClearSpeed, 0.5...2.0, "×")
                    slider("First tap", $t.tapStart, 0...1, "")
                    slider("Last tap", $t.tapEnd, 0...1, "")
                    slider("Tap sharpness", $t.tapSharpness, 0...1, "")
                    slider("Tap spacing", $t.tapSpacing, 0.04...0.2, "s")
                    slider("Swell from", $t.swellFrom, 0...1, "")
                    slider("Swell to", $t.swellTo, 0...1, "")
                    slider("Shake (haptic)", $t.shake, 0...1, "")
                    slider("Shake (on screen)", $t.shakeDistance, 0...12, "pt")
                    slider("Blink tap", $t.blinkIntensity, 0...1, "")
                    slider("Blink sharpness", $t.blinkSharpness, 0...1, "")
                }
                Section("Kept your word") {
                    slider("Second beat after", $t.bonusDelay, 0.6...2.0, "s")
                    slider("Jump", $t.jumpHeight, 0...60, "pt")
                    slider("Second haptic", $t.bonusHaptic, 0...1, "")
                }
                Section("Streak flame and star") {
                    Stepper("Streak: \(t.streakDays) days", value: $t.streakDays, in: 0...999)
                    Text("Passes left").font(.subheadline)
                    Picker("Passes left", selection: $t.passesLeft) {
                        Text("2").tag(2)
                        Text("1").tag(1)
                        Text("0").tag(0)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Perfect month (ring)", isOn: $t.perfectMonth)
                    Button("Play: saved tonight") { onStreak(.saved) }
                    Button("Play: next day (+1)") { onStreak(.nextDay) }
                    Button("Play: jump to the next milestone") { onStreak(.nextMilestone) }
                    slider("Swell", $t.streakSwell, 1.0...1.6, "×")
                    slider("Hop", $t.streakHop, 0...14, "pt")
                    slider("Wisp thickness", $t.wispWidth, 0.5...4, "pt")
                    slider("Wisps rise", $t.wispRise, 10...50, "pt")
                    slider("Star glow at rest", $t.starGlow, 0.3...1.6, "×")
                }
                Section("Streak flicker") {
                    Toggle("Pretend it's after 6pm", isOn: $t.evening)
                    Toggle("Pretend it's after 9pm", isOn: $t.late)
                    slider("Every (after 6pm)", $t.flickerInterval, 2...15, "s")
                    slider("Every (after 9pm)", $t.lateFlickerInterval, 1...10, "s")
                    slider("Grows to", $t.flickerScale, 1.0...1.4, "×")
                    slider("Tips", $t.flickerAngle, 0...20, "°")
                }
                Section("Smoothness") {
                    Text("Hovering an action").font(.subheadline)
                    Picker("Hovering an action", selection: $t.hoverStyle) {
                        Text("Grows").tag(0)
                        Text("Jumps up").tag(1)
                        Text("Jumps, aside quiet").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Text("Lifted already on an action").font(.subheadline)
                    Picker("Lifted already on an action", selection: $t.liftOnAction) {
                        Text("Hold to activate").tag(0)
                        Text("Live right away").tag(1)
                    }
                    .pickerStyle(.segmented)
                    slider("Hold to activate", $t.dwellTime, 0.1...1.2, "s")
                    Picker("Bubble look", selection: $t.bubbleLook) {
                        Text("Board").tag(0)
                        Text("Liquid Glass").tag(1)
                        Text("Clear glass").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Show frame rate", isOn: $t.showFPS)
                    Toggle("Ten bubbles at once (stress test)", isOn: $t.stressTen)
                }
            }
            .navigationTitle("Tuning")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue, specifier: "%.2f")\(unit)").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Slider(value: value, in: range)
        }
    }
}

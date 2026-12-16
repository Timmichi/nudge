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

// MARK: Header: the menu, the date, the chips and the bell on one row; the title alone on the next

struct Header: View {
    /// "FRI, NOV 27 · 1 LEFT TODAY": the day's count is the rule, always in view.
    let dateLine: String
    let dateColor: Color
    /// "Today", or the weekday name when another day is picked in the strip.
    let title: String
    let stars: Int
    let flameKick: Bool
    let reduceMotion: Bool
    let flickerScale: Double
    let flickerAngle: Double
    let streakBurst: StreakBurst?
    let starBoostAt: Date?
    let t: Tuning
    let onStarChip: (CGRect) -> Void
    /// Tapping the title opens the whole week in one list.
    let onWeek: () -> Void
    /// Waiting on yesterday: yesterday still needs answers, so the flame rests, faded (never broken).
    var waitingOnYesterday = false
    /// Today's friends to clear, shown small before the count in place of the date (the strip has the date).
    var faces: [FaceGroup]? = nil
    /// A tab change (A): the title rolls to the next tab's instead of fading.
    var rollsTitle = false
    /// Yesterday was missed, or it's after 6pm with something open: the warning flame, and words saying why.
    var warning: StreakWarning? = nil
    /// The looks that show the words now and then: it's one of those moments (Today times them).
    var warnNow = false
    /// The flame has flown out of the chip for the full-screen moment.
    var flameAway = false
    /// The month ring arriving.
    var ringStart: Date? = nil
    var onStreakChip: (CGRect) -> Void = { _ in }
    /// Tap: what the chip means right now (the streak sheet is F7 task 11). Hold: the streak panel (prototype).
    var onStreakTap: () -> Void = {}
    var onStreakHold: () -> Void = {}

    /// No streak shows a faded flame and 0.
    private var shownDays: Int { t.chipState == 3 ? 0 : t.streakDays }
    /// The warning, when there is a streak to lose.
    private var shownWarning: StreakWarning? { shownDays > 0 ? warning : nil }
    /// "In the chip": a tap opens the words under the chip for a few seconds.
    @State private var warnOpen = false
    /// The two chips' widths, so the words under the streak chip line up with the right edge and point at it.
    @State private var streakChipWidth: CGFloat = 76
    @State private var starChipWidth: CGFloat = 80

    private var flameMood: FlameMood {
        if shownDays == 0 { return .out }
        if let warning { return .warning(warning.level, grey: t.warnGrey) }
        if waitingOnYesterday { return .resting }
        return .alive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Row 1: the menu and the small line; the streak and star chips and the bell on the right.
            HeaderTopRow(eyebrow: dateLine, eyebrowColor: dateColor) {
                if let faces { FaceStack(groups: faces, size: 20, cap: 5) }
            } trailing: {
                HStack(spacing: 6) {
                    chip {
                        LivingFlame(days: shownDays, still: reduceMotion, mood: flameMood,
                                    perfectMonth: t.perfectMonth && shownDays > 0, burst: streakBurst, t: t, ringStart: ringStart)
                            .opacity(flameAway ? 0 : 1)
                        Text("\(shownDays)").font(.system(size: 16, weight: .bold))
                            .foregroundStyle(shownDays == 0 ? Palette.inkSoft : Palette.ink)
                            .contentTransition(.numericText())
                        // "In the chip": the time left, in the warning's red.
                        if let w = shownWarning, t.warnLook == 1 {
                            Text("\(w.left) left").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.warn)
                                .transition(.opacity)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        // "Bubble" now and then, or "In the chip" once tapped: the words hang under the chip,
                        // over Today, so nothing moves down.
                        if let w = shownWarning, (t.warnLook == 3 && warnNow) || (t.warnLook == 1 && warnOpen) {
                            WarnCallout(warning: w, tailFromRight: starChipWidth + 6 + streakChipWidth / 2)
                                .fixedSize()
                                .offset(x: starChipWidth + 6, y: 50)
                                .onTapGesture { withAnimation(.easeOut(duration: 0.25)) { warnOpen = false } }
                                .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onStreakChip($0) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { streakChipWidth = $0 }
                    .onTapGesture { streakTapped() }
                    .onLongPressGesture(minimumDuration: 0.45) { onStreakHold() }
                    chip {
                        GlowStar(still: reduceMotion, boostAt: starBoostAt, t: t)
                        Text(stars >= 10_000 ? String(format: "%.1fk", Double(stars) / 1000) : "\(stars)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText())
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onStarChip($0) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { starChipWidth = $0 }
                }
                .foregroundStyle(Palette.ink)
            }
            // Above the title row, so the words under the chip sit on top of the title.
            .zIndex(1)
            // Row 2: the title alone, at the page margin.
            Button(action: onWeek) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .foregroundStyle(Palette.ink)
                        .contentTransition(rollsTitle && !reduceMotion ? .numericText() : .opacity)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.inkSoft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(height: 42)
            .frame(maxWidth: .infinity, alignment: .leading)
            // "By the title": two small lines in the empty space right of the title, so nothing moves down.
            .overlay(alignment: .trailing) {
                if let w = shownWarning, t.warnLook == 2 {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(w.shortTitle).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.warn)
                        Text(w.shortDetail).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.7))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: 220, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onTapGesture { onStreakTap() }
                    .transition(.opacity)
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: warning)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: warnNow)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: warnOpen)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: t.warnLook)
        .task(id: warnOpen) {
            // "In the chip": the words close by themselves after a few seconds.
            guard warnOpen else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { warnOpen = false }
        }
        .padding(.horizontal, 22)
        // A little closer to the status bar than the system's spacing.
        .padding(.top, -4)
    }

    /// "In the chip" with a warning: a tap opens the words under the chip. Otherwise it says what the chip means.
    private func streakTapped() {
        if shownWarning != nil && t.warnLook == 1 {
            Haptics.shared.offDrop(t)
            warnOpen.toggle()
        } else {
            onStreakTap()
        }
    }

    private func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5, content: content)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 44)
            .glassEffect(.regular.interactive(), in: Capsule())
    }
}

/// The warning's words in a small glass bubble that hangs under the streak chip, its tail pointing up at it.
struct WarnCallout: View {
    let warning: StreakWarning
    /// Where the tail sits, from the bubble's right edge.
    let tailFromRight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(warning.shortTitle).font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.warn)
            Text(warning.shortDetail).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.75))
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.top, 9 + CalloutShape.tail)
        .padding(.bottom, 9)
        .glassEffect(.regular, in: CalloutShape(tailFromRight: tailFromRight))
        .overlay(CalloutShape(tailFromRight: tailFromRight).stroke(Palette.warn.opacity(0.35), lineWidth: 1))
    }
}

/// A rounded box with a small tail on top, under the middle of the streak chip.
struct CalloutShape: Shape {
    static let tail: CGFloat = 7
    let tailFromRight: CGFloat

    func path(in r: CGRect) -> Path {
        // One outline, so the edge runs round the tail without a seam.
        let top = r.minY + Self.tail, radius: CGFloat = 16, x = r.maxX - tailFromRight
        var p = Path()
        p.move(to: CGPoint(x: r.minX + radius, y: top))
        p.addLine(to: CGPoint(x: x - 8, y: top))
        p.addLine(to: CGPoint(x: x, y: r.minY))
        p.addLine(to: CGPoint(x: x + 8, y: top))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: top), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: top), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: top), tangent2End: CGPoint(x: r.maxX, y: top), radius: radius)
        p.closeSubpath()
        return p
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

func noise(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
    sin(t * a) * 0.5 + sin(t * b + 1.3) * 0.3 + sin(t * c + 2.1) * 0.2
}

/// 0 at `a`, 1 at `b`, eased.
func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
    let k = min(max((x - a) / (b - a), 0), 1)
    return k * k * (3 - 2 * k)
}

/// How the flame is doing, apart from its colour (F7 task 9).
enum FlameMood: Equatable {
    case alive
    /// The warning (yesterday was missed, or it's after 6pm with something open): mostly calm, with a beat every
    /// so often (a gust, a throb that drains it towards grey and red, or both). See `WarnLevel` for how it builds
    /// up as the time runs out (`grey`: in the last hour it stays grey).
    case warning(WarnLevel, grey: Bool)
    /// Waiting on yesterday: it rests, faded and barely moving, until yesterday is answered.
    case resting
    /// No streak: faded and grey.
    case out
}

/// How far the warning has built up (Tim, round 3). More than 2 hours left: calm, with a beat now and then.
/// `pulse` (2 hours left): it looks unwell, half drained, and throbs steadily. `wind` (1 hour left): the wind blows
/// across it, the beats come often and hard, and it leans, fighting to stay lit. `out` (0–1) is how far it has gone
/// out: a little at 1 hour left, most of the way in the last 10 minutes.
struct WarnLevel: Equatable {
    var pulse = false
    var wind = false
    var out = 0.0
}

/// One moment of the warning's beats: how hard a gust is pushing (0–1), the throb's swell (0–1) and how far the
/// colour has drained (0–1).
struct WarningBeat {
    var gust = 0.0, throb = 0.0, drain = 0.0

    init() {}

    /// The beats sit at uneven times in a loop, so they never feel like a metronome: about every 6 to 12 s
    /// early on, about every 2 to 3 s once the wind is in. While it only pulses, a throb about every 1.8 s.
    /// 0 is a gust, 1 a throb, 2 both.
    init(time: Double, level: WarnLevel) {
        let urgent = level.wind
        let loop: Double = urgent ? 14 : level.pulse ? 5.4 : 44
        let beats: [(at: Double, kind: Int)] = urgent
            ? [(0, 2), (2.6, 0), (5.1, 1), (7.4, 0), (9.9, 2), (12.1, 0)]
            : level.pulse ? [(0, 1), (1.8, 1), (3.6, 1)]
            : [(0, 0), (8.5, 1), (17.5, 2), (28, 0), (35.5, 1)]
        let ph = time.truncatingRemainder(dividingBy: loop)
        for b in beats {
            var d = ph - b.at
            if d < 0 { d += loop }
            if b.kind != 1 {
                let len = urgent ? 1.7 : 1.3
                let env = d > len ? 0 : d < 0.16 ? smooth(d, 0, 0.16) : 1 - smooth(d, 0.3, len)
                gust = max(gust, env * (1 + 0.15 * sin(time * 31)))
            }
            if b.kind != 0 {
                // Lub-dub, while the colour drains and comes back.
                let bump = { (a: Double, e: Double) in d >= a && d <= e ? sin((d - a) / (e - a) * .pi) : 0 }
                throb = max(throb, max(bump(0, 0.32), 0.75 * bump(0.4, 0.72)))
                drain = max(drain, d > 2 ? 0 : smooth(d, 0, 0.25) * (1 - smooth(d, 0.9, 2)))
            }
        }
    }
}

/// The streak flame: the drawn flame for its tier with a hot core, swaying and stretching on layered noise,
/// a glow that breathes, a white-gold ring for a perfect month, and thin wisps that rise off it.
struct LivingFlame: View {
    let days: Int
    let still: Bool
    var mood: FlameMood = .alive
    let perfectMonth: Bool
    let burst: StreakBurst?
    let t: Tuning
    var size: CGFloat = 20
    /// The month ring arriving: it draws itself round the flame from this moment.
    var ringStart: Date? = nil
    /// 0 lit, 1 gone out (grey and low): the lost sheet animates it.
    var fade: Double = 0

    var body: some View {
        let tier = FlameTier(days: days)
        let k = size / 20
        var warn: (level: WarnLevel, grey: Bool)? = nil
        if case .warning(let l, let g) = mood { warn = (l, g) }
        // Going out in the last hour: never all the way, so it is still there to save.
        let out = mood == .out ? 1 : max(fade, 0.75 * (warn?.level.out ?? 0))
        let urgent = warn?.level.wind ?? false
        return TimelineView(.animation(paused: still)) { tl in
            // Wrapped so the noise stays precise.
            let time = still ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            // Resting barely moves; once the wind is in it's nervous.
            let calm = mood == .resting ? 0.3 : urgent ? 1.6 : 1
            let sway = noise(time, 3.1, 7.7, 13.3) * calm
            let stretch = noise(time, 5.3, 11.9, 17.1) * calm
            let core = noise(time + 4, 6.7, 9.3, 15.7) * (mood == .resting ? 0.4 : 1)
            let beat = warn != nil && !still ? WarningBeat(time: time, level: warn!.level) : WarningBeat()
            // Strongest in the last minutes.
            let force = urgent ? 1.3 + 0.4 * (warn?.level.out ?? 0) : 1.0
            // In the last hour the wind blows from the right: it leans into it and fights back upright.
            let windLean = urgent && !still ? -8 - 4 * sin(time * 2.3) : 0
            let side: Double = urgent ? -1 : Int(time / 9) % 2 == 0 ? 1 : -1
            let colour = warningColour(warn, beat: beat)
            let p = burst.map { min(1, max(0, tl.date.timeIntervalSince($0.start) / $0.duration)) } ?? 1
            // Swells up fast, settles slower; leans side to side as it jumps.
            let swell = still ? 0 : (burst?.strength ?? 0) * smooth(p, 0, 0.22) * (1 - smooth(p, 0.35, 1))
            let lean = still ? 0 : sin(p * .pi * 3) * (1 - p) * (burst?.strength ?? 0)
            let changing = burst.map { $0.from != tier } ?? false
            let grow = changing ? smooth(p, 0.12, 0.42) : 1
            let glowK = (1 - 0.7 * beat.gust) * (1 - 0.5 * colour.grey) * (mood == .resting ? 0.55 : 1) * (1 - out)
            let glow = colour.red > 0.4 ? Color(red: 1, green: 0.25, blue: 0.1) : tier.glow

            ZStack {
                if perfectMonth && out < 1 { ring(time: time, now: tl.date).opacity(1 - out) }
                if urgent && !still { wind(time: time, gust: beat.gust) }
                ZStack {
                    if changing, let from = burst?.from, grow < 1 {
                        flame(from, coreNoise: core).opacity(1 - grow)
                    }
                    flame(tier, coreNoise: core).opacity(grow)
                    // The red at-risk art shows through as it drains.
                    if colour.red > 0 { flame(tier, coreNoise: core, atRiskArt: true).opacity(colour.red) }
                }
                .frame(width: size, height: size)
                .saturation(1 - max(out, colour.grey))
                .brightness(-0.05 * out)
                .opacity(1 - 0.45 * out)
                .scaleEffect(x: (1 - 0.07 * stretch) * (1 + (t.streakSwell - 1) * 0.55 * swell) * (1 + 0.12 * force * beat.gust) * (1 + 0.16 * force * beat.throb),
                             y: (1 + 0.12 * stretch) * (1 + (t.streakSwell - 1) * swell) * (1 - 0.3 * force * beat.gust) * (1 + 0.2 * force * beat.throb) * (1 - 0.22 * out),
                             anchor: .bottom)
                .rotationEffect(.degrees(5 * sway + 9 * lean + 24 * force * beat.gust * side + windLean), anchor: .bottom)
                .offset(y: -t.streakHop * swell * k)
                .shadow(color: glow.opacity((0.5 + 0.2 * stretch + 0.35 * swell + 0.5 * beat.throb) * glowK),
                        radius: size * (0.22 + 0.08 * stretch + 0.4 * swell + 0.25 * beat.throb))
                if !still && out < 0.5 && mood != .resting { wisps(tier, time: time, burst: burst, p: p) }
            }
            .frame(width: size * (perfectMonth ? 1.3 : 1), height: size)
        }
    }

    /// How grey and how red the warning makes it. It drains on a throb; from 2 hours left it stays a little drained
    /// between throbs; in the last hour it's half grey, and mostly grey in a gust (or all grey, in the grey look).
    /// With Reduce Motion nothing moves, so the colour says it: the red at-risk art, greyed as the time runs out.
    private func warningColour(_ warn: (level: WarnLevel, grey: Bool)?, beat: WarningBeat) -> (grey: Double, red: Double) {
        guard let warn else { return (0, 0) }
        let urgent = warn.level.wind
        if still { return (urgent ? (warn.grey ? 0.95 : 0.5) : warn.level.pulse ? 0.25 : 0, 1) }
        if urgent && warn.grey { return (0.95, 0.6 * beat.drain) }
        let unwell = warn.level.pulse && !urgent
        let grey = min(1, (urgent ? 0.45 + 0.35 * beat.gust : unwell ? 0.3 : 0) + 0.8 * beat.drain)
        let red = min(1, 0.85 * beat.drain + (urgent ? 0.25 : unwell ? 0.35 : 0))
        return (grey, red)
    }

    /// The last hour: thin streaks of air blowing across from the right, thicker in a gust.
    private func wind(time: Double, gust: Double) -> some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                let q = (time / (0.95 - 0.1 * Double(i % 2)) + Double(i) * 0.27).truncatingRemainder(dividingBy: 1)
                Capsule()
                    .fill(LinearGradient(colors: [.clear, Palette.inkSoft.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: size * (1.1 + 0.4 * gust), height: max(1, size * (0.06 + 0.03 * gust)))
                    .offset(x: size * (2.1 - 4.2 * q), y: size * [-0.32, 0.02, 0.28, -0.12][i] + size * 0.05 * sin(q * 7 + Double(i)))
                    .opacity(sin(q * .pi) * (0.45 + 0.55 * gust))
            }
        }
        .allowsHitTesting(false)
    }

    /// The flame art with its core sitting low inside it, scaled to the tier's height.
    private func flame(_ tier: FlameTier, coreNoise: Double, atRiskArt: Bool = false) -> some View {
        let k = tier.height
        return ZStack {
            Image(atRiskArt ? "flame-at-risk" : tier.image).resizable()
            Image("flame-core").resizable()
                .saturation(tier.whiteCore ? 0.1 : 1)
                .brightness(tier.whiteCore ? 0.12 : 0)
                .frame(width: size * 0.44 * k, height: size * 0.44 * k)
                .scaleEffect(x: 1 - 0.1 * coreNoise, y: 1 + 0.18 * coreNoise, anchor: .bottom)
                .rotationEffect(.degrees(7 * coreNoise), anchor: .bottom)
                .offset(y: size * (0.48 - 0.333 * k))
        }
    }

    /// Perfect month: a thin white-gold ring behind the flame, whatever its colour. Look B adds a glint that runs
    /// round it. When the month is first earned the ring draws itself round, led by the glint, and flashes once.
    private func ring(time: Double, now: Date) -> some View {
        let lw = max(1.5, size * 0.08)
        let d = size * 1.3
        let since = ringStart.map { now.timeIntervalSince($0) } ?? 99
        let drawn = still ? 1 : smooth(since, 0, 1.1)
        let flash = still ? 0 : smooth(since, 0.9, 1.15) * (1 - smooth(since, 1.15, 1.9))
        let arriving = since < 1.1 && !still
        let glintOn = arriving || (t.ringLook == 1 && !still)
        let angle = arriving ? drawn * 2 * .pi : time * 1.5
        return ZStack {
            Circle()
                .trim(from: 0, to: drawn)
                .stroke(LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.88), Color(red: 1, green: 0.8, blue: 0.38)],
                                       startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: d - lw, height: d - lw)
                .shadow(color: Color(red: 1, green: 0.8, blue: 0.3).opacity(0.75 + 0.25 * flash), radius: size * (0.15 + 0.35 * flash))
            if glintOn {
                Image(systemName: "sparkle")
                    .font(.system(size: size * (arriving ? 0.42 : 0.3), weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .white, radius: 3)
                    .shadow(color: Color(red: 1, green: 0.85, blue: 0.4), radius: 4)
                    .scaleEffect(arriving ? 1 : 0.75 + 0.35 * sin(time * 7))
                    .offset(x: (d - lw) / 2 * sin(angle), y: -(d - lw) / 2 * cos(angle))
            }
        }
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
        let k = size / 20
        return Wisp()
            .fill(LinearGradient(colors: [tier.glow.opacity(0.95), tier.glow.opacity(0.35)], startPoint: .bottom, endPoint: .top))
            .frame(width: t.wispWidth * 2.2 * k, height: size * 0.55)
            .rotationEffect(.degrees(side * 40 + 10 * sin(q * 4 + seed)))
            .offset(x: size * side + size * 0.08 * sin(q * 5 + seed * 2), y: -size * 0.35 - t.wispRise * k * q)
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

// MARK: Bubble

struct BubbleView: View {
    let bubble: Bubble
    let size: CGFloat
    let evening: Bool
    let look: Int
    /// The old time ring and hourglass on what costs a strike tonight (tuning: day progress "Rings").
    var rings = false

    var body: some View {
        ZStack {
            if bubble.costsStrikeTonight && rings { timeRing }
            content
                .frame(width: size, height: size)
                .modifier(BubbleSurface(look: look, size: size))
            stampView
                .offset(x: size * 0.35, y: -size * 0.35)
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
                if bubble.costsStrikeTonight && rings { Image(systemName: "hourglass") }
                Text(bubble.label(evening: evening, rings: rings))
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

    /// The stamp on the rim: what the bubble is, as an icon, in the label's colour (board "your real week v2").
    private var stampView: some View {
        let st = bubble.stamp
        return ZStack {
            Circle().fill(st.color)
            Circle().stroke(Palette.cream, lineWidth: 1.5)
            if st.asset {
                Image(st.icon).renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 13, height: 13)
            } else {
                Image(systemName: st.icon).font(.system(size: 11.5, weight: .bold))
            }
        }
        .foregroundStyle(Palette.cream)
        .frame(width: 26, height: 26)
        .shadow(color: st.color.opacity(0.3), radius: 4, y: 2)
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
        let drops = Drop.menu(for: bubble)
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

// MARK: Day strip (layout B): a week of days in the app's glass pills, the next one peeking

struct DayStrip: View {
    /// How many bubbles each day holds.
    let counts: [Int]
    let selected: Int
    /// Today's friends (lit once everything for them is answered), and who's on each other day.
    var todayGroups: [FaceGroup] = []
    var dayFriends: [[String]] = []
    /// Today: how many done out of how many still for today ("1 / 3").
    var todayDone = 0
    var todayTotal = 0
    /// Also draw a ring round today's card that fills as you answer (tuning).
    var todayRing = false
    /// A promise was called off today: everything left can be done, but the day won't count as cleared.
    var todayBroken = false
    var evening = false
    /// The list of today's people is open (the card's chevron flips).
    var peopleOpen = false
    let onSelect: (Int) -> Void

    private let green = Color(red: 0.24, green: 0.68, blue: 0.42)
    /// The picked day as drawn: it follows `selected` with its own spring, so today's card visibly contracts
    /// and grows even though the day itself swaps in one frame.
    @State private var shown = 0

    /// Board "the day strip", design 2: today is a wide card with today's faces and the count; the other
    /// days are pills with who's on them. Tapping today's card while on today opens today's people.
    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Week.dates.indices, id: \.self) { i in
                    let on = i == shown
                    Button { onSelect(i) } label: {
                        Group { if i == 0 { todayCard(on: on) } else { dayPill(i, on: on) } }
                            .frame(height: 64)
                            .contentShape(RoundedRectangle(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(on ? .regular.tint(Palette.ink).interactive() : .regular.interactive(), in: RoundedRectangle(cornerRadius: 22))
                    .overlay {
                        if i == 0 && todayRing && todayTotal > 0 {
                            let p = Double(todayDone) / Double(todayTotal)
                            RoundedRectangle(cornerRadius: 25).inset(by: -3)
                                .trim(from: 0, to: max(p, 0.001))
                                .stroke(p >= 1 ? green : (evening ? Palette.maroon : Palette.label), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: p)
                                .allowsHitTesting(false)
                        }
                    }
                    .id(i)
                }
            }
            .padding(.vertical, 5)
        }
        .contentMargins(.horizontal, 22, for: .scrollContent)
        .scrollClipDisabled()
        .onChange(of: selected, initial: true) { _, d in
            withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { shown = d }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { proxy.scrollTo(d) }
        }
        }
    }

    /// Picked, today is the wide card with its faces; on another day it contracts to a pill like the others,
    /// still saying "1 / 6", with its faces small and stacked.
    @ViewBuilder private func todayCard(on: Bool) -> some View {
        let all = todayTotal > 0 && todayDone >= todayTotal && !todayBroken
        let count = HStack(spacing: 2) {
            if all { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)) }
            Text("\(todayDone) / \(todayTotal)").contentTransition(.numericText())
        }
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(all ? green : on ? Palette.gold : (evening ? Palette.maroon : Palette.ink))
        .animation(.snappy, value: todayDone)
        if on {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text("Today").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    Spacer(minLength: 4)
                    if todayTotal > 0 { count }
                    if !todayGroups.isEmpty {
                        Image(systemName: peopleOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                if todayGroups.isEmpty {
                    Text("Nothing today").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                } else {
                    FaceStack(groups: todayGroups, size: 22, cap: 5, dark: true)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: 184, alignment: .leading)
            .transition(.opacity)
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text("Today").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.ink)
                    if todayTotal > 0 { count }
                }
                HStack(spacing: -6) {
                    ForEach(todayGroups.prefix(3)) { g in
                        Image("head-\(g.friend)").resizable().scaledToFill()
                            .frame(width: 20, height: 20).clipShape(Circle())
                            .grayscale(g.cleared ? 0 : 1).opacity(g.cleared ? 1 : 0.6)
                            .background(Circle().fill(.white).padding(-1.5))
                    }
                    if todayGroups.count > 3 {
                        Text("+\(todayGroups.count - 3)").font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Palette.inkSoft).padding(.leading, 9)
                    }
                }
                .frame(height: 20)
            }
            .padding(.horizontal, 12)
            .transition(.opacity)
        }
    }

    private func dayPill(_ i: Int, on: Bool) -> some View {
        let friends = i < dayFriends.count ? dayFriends[i] : []
        return VStack(spacing: 6) {
            Text(Week.short3[i]).font(.system(size: 13, weight: .bold))
                .foregroundStyle(on ? .white : Palette.ink)
            if friends.isEmpty {
                Text("–").font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? .white.opacity(0.7) : Palette.inkSoft)
                    .frame(height: 20)
            } else {
                HStack(spacing: -6) {
                    ForEach(friends.prefix(2), id: \.self) { f in
                        Image("head-\(f)").resizable().scaledToFill()
                            .frame(width: 20, height: 20).clipShape(Circle())
                            .background(Circle().fill(.white).padding(-1.5))
                    }
                    if friends.count > 2 {
                        Text("+\(friends.count - 2)").font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(on ? .white : Palette.inkSoft)
                            .padding(.leading, 9)
                    }
                }
                .frame(height: 20)
            }
        }
        .frame(width: 62)
    }
}

/// One friend on today: their bubbles and which are done.
struct PersonRow: Identifiable {
    let friend: String
    let who: String
    let items: [(title: String, done: Bool)]
    var id: String { friend }
    var left: Int { items.filter { !$0.done }.count }
}

/// Tapping today's card: today's people at a size you can recognise, with their name and what's for them,
/// open ones first. Tapping someone opens their bubble's menu. Many friends scroll.
struct TodayPeoplePanel: View {
    let rows: [PersonRow]
    let done: Int
    let total: Int
    let onPick: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Today's people").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                Text("\(done) of \(total) done").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "chevron.up").font(.system(size: 12, weight: .heavy)).foregroundStyle(Palette.inkSoft)
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(rows) { r in
                        Button { onPick(r.friend) } label: {
                            HStack(spacing: 12) {
                                Image("head-\(r.friend)").resizable().scaledToFill()
                                    .frame(width: 40, height: 40).clipShape(Circle())
                                    .background(Circle().fill(.white).padding(-2))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.who).font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
                                    Text(r.items.map { ($0.done ? "✓ " : "") + $0.title }.joined(separator: " · "))
                                        .font(.system(size: 12)).foregroundStyle(Palette.inkSoft).lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                if r.left == 0 {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20))
                                        .foregroundStyle(Color(red: 0.24, green: 0.68, blue: 0.42))
                                } else {
                                    Text("\(r.left) to go").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.maroon)
                                }
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(r.left == 0 ? 0.45 : 0.8)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(rows.count) * 68 - 8, 340))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 24).fill(.white.opacity(0.75)))
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: Palette.ink.opacity(0.15), radius: 20, y: 10)
        .padding(.horizontal, 12)
    }
}

// MARK: Clear today: a face for each friend on today, lit once everything for them is answered

/// One friend's bubbles on today: how many, and how many answered.
struct FaceGroup: Identifiable {
    let friend: String
    let total: Int
    let done: Int
    var id: String { friend }
    var cleared: Bool { done >= total }
}

/// Today's friends as small faces: faded with a dashed rim while something for them is open, in colour with
/// a check once all of it is answered. A friend with more than one bubble shows how many are left on a small
/// badge. Past `cap` faces the rest fold into "+N".
struct FaceStack: View {
    let groups: [FaceGroup]
    let size: CGFloat
    let cap: Int
    /// On the dark (picked) card: brighter open faces, a gold count badge.
    var dark = false

    var body: some View {
        let shown = groups.count > cap ? Array(groups.prefix(cap - 1)) : groups
        // Side by side with a small gap (overlapping hid the count badge under the next face).
        HStack(spacing: size * 0.3) {
            ForEach(shown) { g in face(g) }
            if groups.count > shown.count {
                Text("+\(groups.count - shown.count)")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(width: size, height: size)
                    .background(Circle().fill(.white))
            }
        }
    }

    private func face(_ g: FaceGroup) -> some View {
        Image("head-\(g.friend)")
            .resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .grayscale(g.cleared ? 0 : 1)
            .opacity(g.cleared ? 1 : (dark ? 0.7 : 0.45))
            .background(Circle().fill(.white).padding(-1.5))
            .overlay(Circle().stroke(Palette.inkSoft.opacity(g.cleared ? 0 : 0.6), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2])).padding(-1.5))
            .overlay(alignment: .topTrailing) {
                if !g.cleared && g.total > 1 {
                    Text("\(g.total - g.done)")
                        .font(.system(size: size * 0.4, weight: .heavy))
                        .foregroundStyle(dark ? Palette.ink : .white)
                        .frame(width: size * 0.5, height: size * 0.5)
                        .background(Circle().fill(dark ? Palette.gold : Palette.ink))
                        .offset(x: size * 0.18, y: -size * 0.14)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if g.cleared {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.white, Color(red: 0.24, green: 0.68, blue: 0.42))
                        .offset(x: size * 0.12, y: size * 0.12)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(g.cleared ? 1 : 0.94)
            .animation(.spring(response: 0.35, dampingFraction: 0.5), value: g.cleared)
            .animation(.snappy, value: g.done)
    }
}

/// A first-time hint as quiet words in the background: no pill, so it never reads as something to tap,
/// breathing slowly so the eye finds it.
struct HintLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(Palette.inkSoft)
        .phaseAnimator([false, true]) { v, dim in
            v.opacity(dim ? 0.45 : 0.9)
        } animation: { _ in .easeInOut(duration: 1.8) }
        .allowsHitTesting(false)
    }
}

/// Until someone has changed day once: the next day's name peeks in at the right edge and nudges left now
/// and then. Tapping it goes there too.
struct NextDayPeek: View {
    let name: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(name).font(.system(size: 13, weight: .bold))
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .heavy))
            }
            .foregroundStyle(Palette.ink)
            .padding(.leading, 12).padding(.trailing, 18).frame(height: 32)
            .background(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16).fill(.white.opacity(0.9)))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .phaseAnimator([false, true]) { v, out in
            v.offset(x: out ? -10 : 0)
        } animation: { out in out ? .spring(response: 0.35, dampingFraction: 0.5).delay(2.2) : .easeOut(duration: 0.4) }
    }
}

/// The held friend's name, pips and how it's going, at the left as on the holding screen.
struct FriendName: View {
    let friend: String
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name)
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

/// Set-ups to try from the tuning panel.
enum Scenario { case week, busyToday, hints, nextMorning, settleItself }

/// Takes no inputs: it reads the one Tuning and the chrome from the environment, so nothing outside it rebuilds it
/// (see PanelActions).
struct TuningPanel: View {
    @Environment(Tuning.self) private var tuning
    @Environment(ChromeModel.self) private var chrome
    @State private var copied = false

    var body: some View {
        @Bindable var t = tuning
        NavigationStack {
            Form {
                Section {
                    Button("Your week (start over)") { onScenario(.week) }
                    Button("Busy Friday: 6 bubbles that scroll") { onScenario(.busyToday) }
                    Button("Next morning: Saturday, with Friday to settle") { onScenario(.nextMorning) }
                    Button("Let Saturday end without settling") { onScenario(.settleItself) }
                    Button("Show the first-time hints again") { onScenario(.hints) }
                    Picker("Clear today shows as", selection: $t.dayProgress) {
                        Text("Count on today's pill").tag(2)
                        Text("Count and a ring").tag(1)
                        Text("Rings on bubbles (before)").tag(0)
                    }
                    Picker("Sheets are made of", selection: $t.sheetLook) {
                        Text("White").tag(0)
                        Text("Frosted glass").tag(1)
                        Text("Soft blue").tag(2)
                    }
                    Toggle("Today's faces above the title", isOn: $t.showFaces)
                    slider("Undo stays for", $t.undoTime, 3...12, "s")
                    slider("Swipe this far to change day", $t.pageDistance, 60...260, "pt")
                    slider("While swiping days, bubbles move (1 = as far as your finger)", $t.pageFollow, 0.3...1.0, "×")
                    Toggle("Pretend it's after 6pm", isOn: $t.evening)
                    Toggle("Pretend it's after 9pm", isOn: $t.late)
                    Stepper("Streak: \(t.streakDays) days", value: $t.streakDays, in: 0...999)
                    Picker("Passes left this month", selection: $t.passesLeft) {
                        Text("2").tag(2)
                        Text("1").tag(1)
                        Text("0").tag(0)
                    }
                } header: {
                    Text("Scenarios")
                } footer: {
                    Text("Sunday always has 6 bubbles too. Calling off today's promise with 0 passes shows the streak at risk.")
                }
                Section("Moments") {
                    Button("Play the all-clear moment") { onAllClear() }
                    Button("Play: streak saved tonight") { onStreak(.saved) }
                    Button("Play: next day (+1)") { onStreak(.nextDay) }
                    Button("Play: jump to the next milestone") { onStreak(.nextMilestone) }
                }
                Section {
                    Button(copied ? "Copied" : "Copy these numbers") {
                        UIPasteboard.general.string = t.summary
                        copied = true
                    }
                    Button("Reset numbers to the spec's", role: .destructive) { onResetTuning() }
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
                    Toggle("Perfect month (ring)", isOn: $t.perfectMonth)
                    slider("Swell", $t.streakSwell, 1.0...1.6, "×")
                    slider("Hop", $t.streakHop, 0...14, "pt")
                    slider("Wisp thickness", $t.wispWidth, 0.5...4, "pt")
                    slider("Wisps rise", $t.wispRise, 10...50, "pt")
                    slider("Star glow at rest", $t.starGlow, 0.3...1.6, "×")
                }
                Section("Streak flicker") {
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
            .accessibilityIdentifier("panel")
            .navigationTitle("Tuning")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func onScenario(_ sc: Scenario) {
        chrome.showTuning = false
        chrome.panelActions.scenario(sc)
    }

    private func onAllClear() {
        chrome.showTuning = false
        Task { try? await Task.sleep(for: .seconds(0.4)); chrome.panelActions.allClear() }
    }

    private func onStreak(_ demo: StreakDemo) {
        chrome.showTuning = false
        Task { try? await Task.sleep(for: .seconds(0.4)); chrome.panelActions.streakDemo(demo) }
    }

    private func onResetTuning() { chrome.panelActions.resetTuning() }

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

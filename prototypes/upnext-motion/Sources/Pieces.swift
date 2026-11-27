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
                                LivingFlame(still: reduceMotion, atRisk: evening)
                                Text("41").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                            }
                        }
                        ZStack {
                            Image(systemName: "shield").font(.system(size: 15))
                            Text("1").font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(Palette.label)
                    }
                    chip {
                        GlowStar(still: reduceMotion)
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

// MARK: Living flame, glowing star, evening pulse

/// The streak flame, flickering like a real one: an outer flame and a hot inner core that sway and
/// stretch on their own rhythms (layered noise), a glow that breathes with it, and the odd ember.
struct LivingFlame: View {
    let still: Bool
    let atRisk: Bool

    private func noise(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        (sin(t * a) * 0.5 + sin(t * b + 1.3) * 0.3 + sin(t * c + 2.1) * 0.2)
    }

    var body: some View {
        TimelineView(.animation(paused: still)) { tl in
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate
            let sway = noise(t, 3.1, 7.7, 13.3)
            let stretch = noise(t, 5.3, 11.9, 17.1)
            let core = noise(t + 4, 6.7, 9.3, 15.7)
            let ember = (t * 0.7).truncatingRemainder(dividingBy: 1)
            ZStack {
                Image(systemName: "flame.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: atRisk && still ? [Color(red: 0.95, green: 0.35, blue: 0.2), Color(red: 0.8, green: 0.15, blue: 0.1)]
                                                    : [Color(red: 1, green: 0.7, blue: 0.2), Color(red: 1, green: 0.38, blue: 0.12), Color(red: 0.9, green: 0.2, blue: 0.15)],
                                                    startPoint: .top, endPoint: .bottom))
                    .scaleEffect(x: 1 - 0.07 * stretch, y: 1 + 0.12 * stretch, anchor: .bottom)
                    .rotationEffect(.degrees(5 * sway), anchor: .bottom)
                Image(systemName: "flame.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.8), Color(red: 1, green: 0.85, blue: 0.35)], startPoint: .top, endPoint: .bottom))
                    .scaleEffect(x: 1 - 0.1 * core, y: 1 + 0.18 * core, anchor: .bottom)
                    .rotationEffect(.degrees(7 * core), anchor: .bottom)
                    .offset(y: 3)
                if !still {
                    Circle().fill(Color(red: 1, green: 0.75, blue: 0.3))
                        .frame(width: 2, height: 2)
                        .offset(x: 3 * sin(t * 2), y: -6 - 10 * ember)
                        .opacity(1 - ember)
                }
            }
            .shadow(color: Color(red: 1, green: 0.5, blue: 0.12).opacity(0.5 + 0.25 * stretch), radius: 5 + 2 * stretch)
            .frame(width: 18, height: 20)
        }
    }
}

/// The stars-chip star from the design: rounded, with its own warm-gold, pink, lilac and sky colours
/// (not a rainbow), no white outline, a soft glow that breathes, and a little glint that twinkles now and then.
struct GlowStar: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(paused: still)) { tl in
            // Wrapped so the angle stays small: huge angles break the gradient on the GPU.
            let t = still ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            let breathe = 0.5 + 0.5 * sin(t * 1.7)
            let cycle = t.truncatingRemainder(dividingBy: 3.4)
            let glint = cycle < 0.5 ? sin(cycle / 0.5 * .pi) : 0
            ZStack {
                RoundedStar()
                    .fill(AngularGradient(stops: [
                        .init(color: Color(red: 1, green: 0.79, blue: 0.24), location: 0),
                        .init(color: Color(red: 1, green: 0.56, blue: 0.69), location: 0.3),
                        .init(color: Color(red: 0.73, green: 0.58, blue: 1), location: 0.55),
                        .init(color: Color(red: 0.44, green: 0.76, blue: 1), location: 0.78),
                        .init(color: Color(red: 1, green: 0.79, blue: 0.24), location: 1),
                    ], center: .center, angle: .degrees(still ? 0 : t * 12)))
                    .frame(width: 18, height: 18)
                    .scaleEffect(1 + 0.04 * breathe)
                    .shadow(color: Color(red: 1, green: 0.56, blue: 0.69).opacity(0.35 + 0.3 * breathe), radius: 4 + 3 * breathe)
                    .shadow(color: Color(red: 1, green: 0.79, blue: 0.24).opacity(0.3), radius: 2)
                Image(systemName: "sparkle")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .white, radius: 3)
                    .scaleEffect(0.3 + 0.9 * glint)
                    .opacity(glint)
                    .offset(x: 7, y: -7)
            }
            .frame(width: 20, height: 20)
        }
    }
}

/// A five-point star with rounded points, like the one in the design.
struct RoundedStar: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY + r.height * 0.03)
        let outer = min(r.width, r.height) / 2, inner = outer * 0.48
        var pts: [CGPoint] = []
        for i in 0..<10 {
            let rad = i.isMultiple(of: 2) ? outer : inner
            let a = Double(i) * .pi / 5 - .pi / 2
            pts.append(CGPoint(x: c.x + CGFloat(cos(a)) * rad, y: c.y + CGFloat(sin(a)) * rad))
        }
        var p = Path()
        let round: CGFloat = outer * 0.16
        for i in 0..<10 {
            let prev = pts[(i + 9) % 10], cur = pts[i], next = pts[(i + 1) % 10]
            func toward(_ a: CGPoint, _ b: CGPoint, _ d: CGFloat) -> CGPoint {
                let len = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                return CGPoint(x: a.x + (b.x - a.x) / len * d, y: a.y + (b.y - a.y) / len * d)
            }
            let p1 = toward(cur, prev, round), p2 = toward(cur, next, round)
            if i == 0 { p.move(to: p1) } else { p.addLine(to: p1) }
            p.addQuadCurve(to: p2, control: cur)
        }
        p.closeSubpath()
        return p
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

struct TuningPanel: View {
    @Bindable var t: Tuning
    let onResetBubbles: () -> Void
    let onResetTuning: () -> Void
    let onAllClear: () -> Void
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

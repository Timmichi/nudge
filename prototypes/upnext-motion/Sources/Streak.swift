import SwiftUI

// MARK: The streak's big moments (F7 tasks 9 and 10), tried here before the app

/// One time the streak goes up. RootView draws it over everything; when the flame lands back in the chip,
/// Today takes the new number.
struct StreakMoment: Equatable, Identifiable {
    let id = UUID()
    let from: Int
    let to: Int
    var milestone: Bool { Milestone.isMilestone(to) }
}

/// Why the streak flame is warning, and how long is left before the day ends (3 AM). The words show without a tap,
/// in one of the looks in `Tuning.warnLook`, and never push Today down (Tim, round 3).
struct StreakWarning: Equatable {
    enum Why: Equatable {
        /// Yesterday was missed: today must be cleared or the streak starts again (never miss twice).
        case missedYesterday
        /// It's after 6pm and this many things on Today still need an answer.
        case openTonight(Int)
    }

    let why: Why
    let days: Int
    let minutesLeft: Int

    /// The last 2 hours before it's lost: the words say the time left.
    var urgent: Bool { minutesLeft <= 120 }

    /// How the flame shows the time left (Tim, round 3): calm with a beat now and then; from 2 hours left it looks
    /// unwell and pulses; from 1 hour the wind comes in and it starts to go out, most in the last minutes.
    var level: WarnLevel {
        WarnLevel(pulse: minutesLeft <= 120, wind: minutesLeft <= 60,
                  out: minutesLeft <= 60 ? smooth(Double(70 - minutesLeft), 0, 60) : 0)
    }

    var title: String {
        switch why {
        case .missedYesterday: urgent ? "Missed yesterday · \(left) left" : "Missed yesterday"
        case .openTonight(let n): (n == 1 ? "1 thing left today" : "\(n) things left today") + (urgent ? " · \(left) left" : "")
        }
    }

    var detail: String {
        switch why {
        case .missedYesterday: "Do something for a friend by 3 AM to keep \(days) days"
        case .openTonight(let n): "Answer \(n == 1 ? "it" : "them") by 3 AM to reach \(days + 1) days"
        }
    }

    /// The short line beside the title: what's wrong and how long is left.
    var shortTitle: String {
        switch why {
        case .missedYesterday: "Missed yesterday · \(left) left"
        case .openTonight(let n): "\(n) to answer · \(left) left"
        }
    }

    /// The short fix under it.
    var shortDetail: String {
        switch why {
        case .missedYesterday: "Do something for a friend by 3 AM"
        case .openTonight(let n): "Answer \(n == 1 ? "it" : "them") by 3 AM"
        }
    }

    /// How long is left before 3 AM: "8 h", "1 h 30 min", "10 min".
    var left: String {
        let h = minutesLeft / 60, m = minutesLeft % 60
        return h == 0 ? "\(m) min" : m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}

extension Palette {
    /// The warning's words: the flame's own deep ember red (the flame's colours are the colour rule's named exception).
    static let warn = Color(red: 0.78, green: 0.24, blue: 0.08)
}

extension FlameTier {
    var name: String {
        switch self {
        case .starter: "small"
        case .orange: "orange"
        case .gold: "gold"
        case .blue: "blue"
        case .violet: "violet"
        }
    }

    /// The night look's milestone flood: light at the flame, the flame's colour at the edges.
    var flood: [Color] {
        switch self {
        case .starter, .orange: [Color(red: 1, green: 0.96, blue: 0.9), Color(red: 1, green: 0.7, blue: 0.42)]
        case .gold: [Color(red: 1, green: 0.98, blue: 0.9), Color(red: 1, green: 0.82, blue: 0.36)]
        case .blue: [Color(red: 0.93, green: 0.97, blue: 1), Color(red: 0.5, green: 0.79, blue: 1)]
        case .violet: [Color(red: 0.97, green: 0.93, blue: 1), Color(red: 0.78, green: 0.57, blue: 1)]
        }
    }
}

extension Milestone {
    /// The milestone said in words, under the number.
    static func words(_ days: Int) -> String {
        switch days {
        case 7: "A week in a row"
        case 14: "2 weeks in a row"
        case 365: "A year in a row"
        default: "\(days) days in a row"
        }
    }
}

/// The streak going up, full screen (main spec F7): the screen dims, the flame flies out of the chip and grows
/// large in the middle, swells, hops and leans with wisps rising off its tip, and the number ticks up. A milestone
/// gets the bigger version: four wisps, more sparks, the milestone in words, and the flame growing into its new
/// colour. A tap anywhere sends the flame back into the chip.
///
/// Looks: glass (Today dims under frosted glass), night (a dark sky with embers rising; a milestone floods the
/// screen with the flame's new colour, from the explore board's "Moment A · 30 days"), or glass every day and
/// night for milestones.
struct StreakMomentView: View {
    let moment: StreakMoment
    let chip: CGRect
    let t: Tuning
    let onDone: () -> Void

    private enum Phase { case start, up, leaving }
    @State private var phase = Phase.start
    @State private var flameDays: Int
    @State private var shown: Int
    @State private var burst: StreakBurst?
    @State private var sparkAt: Date?
    @State private var said = false
    @State private var hint = false
    @State private var flooded = false
    @State private var canTap = false
    @State private var pop = false
    @State private var lineIn = false
    /// Something to hold onto: about what you did (by what it counted as), or a general line about friendship.
    private let line: StreakLine

    init(moment: StreakMoment, chip: CGRect, t: Tuning, onDone: @escaping () -> Void) {
        self.moment = moment
        self.chip = chip
        self.t = t
        self.onDone = onDone
        line = StreakLines.line(day: moment.to, mode: t.lineMode, kind: t.lineKind)
        _flameDays = State(initialValue: moment.from)
        _shown = State(initialValue: moment.from)
    }

    private var night: Bool { t.momentLook == 1 || (t.momentLook == 2 && moment.milestone) }
    private var tier: FlameTier { FlameTier(days: flameDays) }
    private var grewColour: Bool { FlameTier(days: moment.from) != FlameTier(days: moment.to) }
    private var ink: Color { flooded ? Palette.ink : .white }
    private var inkSoft: Color { flooded ? Palette.inkSoft : .white.opacity(0.78) }

    var body: some View {
        GeometryReader { geo in
            let o = geo.frame(in: .global).origin
            let size = geo.size
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.38)
            let big: CGFloat = moment.milestone ? 190 : 150
            let home = chip == .zero ? CGPoint(x: size.width - 120, y: 80)
                                     : CGPoint(x: chip.minX + 22 - o.x, y: chip.midY - o.y)
            let up = phase == .up
            ZStack {
                backdrop(size, centre: centre)
                    .opacity(up ? 1 : 0)
                if let sparkAt {
                    ParticleBurst(origin: CGPoint(x: centre.x, y: centre.y - big * 0.1),
                                  count: moment.milestone ? 44 : 20, power: moment.milestone ? 230 : 140,
                                  colors: [tier.glow, .white, Palette.gold])
                        .id(sparkAt)
                    if moment.milestone && !night {
                        Shockwave(origin: centre, color: tier.glow.opacity(0.8)).id(sparkAt)
                    }
                }
                if !night {
                    // The glass chip grows into one of Today's bubbles, with the flame inside; it wobbles on the thump.
                    Color.clear.frame(width: big * 1.55, height: big * 1.55)
                        .modifier(BubbleSurface(look: 0, size: big * 1.55))
                        .scaleEffect((up ? 1 : 0.15) * (pop ? 1.07 : 1))
                        .opacity(up ? 1 : 0)
                        .position(up ? CGPoint(x: centre.x, y: centre.y + big * 0.04) : home)
                }
                LivingFlame(days: flameDays, still: false, perfectMonth: false, burst: burst, t: t, size: big)
                    .scaleEffect(up ? 1 : 20 / big)
                    .position(up ? centre : home)
                VStack(spacing: 4) {
                    Text("\(shown)")
                        .font(.system(size: 96, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(shown)))
                        .foregroundStyle(ink)
                    if moment.milestone && said {
                        Text(Milestone.words(moment.to))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                        if grewColour {
                            Text("Your flame is \(FlameTier(days: moment.to).name) now.")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(inkSoft)
                                .transition(.opacity)
                        }
                    } else {
                        Text("days in a row")
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(inkSoft)
                    }
                    VStack(spacing: 6) {
                        Text(line.author == nil ? line.text : "“\(line.text)”")
                            .font(.system(size: 18, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                        if let author = line.author {
                            Text(author).font(.system(size: 14, weight: .semibold)).foregroundStyle(inkSoft)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 310)
                    .padding(.top, 18)
                    .opacity(lineIn ? 1 : 0)
                    .offset(y: lineIn ? 0 : 8)
                }
                .shadow(color: .black.opacity(flooded ? 0 : 0.18), radius: 8)
                // Hangs from just under the bubble (glass) or the flame (night), so lines appearing never move the number.
                .frame(width: size.width - 40, height: 440, alignment: .top)
                .position(x: centre.x, y: centre.y + (night ? big * 0.5 + 24 : big * 0.78 + 14) + 220)
                .opacity(up ? 1 : 0)
                .scaleEffect(up ? 1 : 0.85)
                Text("Tap anywhere to close")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(inkSoft)
                    .position(x: centre.x, y: size.height - 70)
                    .opacity(hint && up ? 1 : 0)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { leave() }
        }
        .ignoresSafeArea()
        .task { await play() }
    }

    @ViewBuilder
    private func backdrop(_ size: CGSize, centre: CGPoint) -> some View {
        let glowAt = UnitPoint(x: 0.5, y: centre.y / max(size.height, 1))
        if night {
            ZStack {
                LinearGradient(colors: [Color(red: 0.04, green: 0.08, blue: 0.2), Color(red: 0.11, green: 0.16, blue: 0.36)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [tier.glow.opacity(0.35), .clear], center: glowAt, startRadius: 0, endRadius: 300)
                Embers(color: tier.glow)
                // A milestone floods the screen with the new colour, from the flame outwards.
                RadialGradient(colors: FlameTier(days: moment.to).flood, center: glowAt, startRadius: 20, endRadius: size.height * 0.75)
                    .mask(Circle().frame(width: size.height * 2.4, height: size.height * 2.4)
                        .scaleEffect(flooded ? 1 : 0.01)
                        .position(centre))
            }
        } else {
            // Today's sky at dusk: frosted, dimmed blue rather than grey, warm where the flame is.
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(colors: [Color(red: 0.1, green: 0.19, blue: 0.42).opacity(0.62),
                                        Color(red: 0.16, green: 0.3, blue: 0.58).opacity(0.38)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [tier.glow.opacity(0.55), .clear], center: glowAt, startRadius: 0, endRadius: 300)
            }
        }
    }

    /// The beats, timed to the fire rumble: out of the chip, swell and hop, the number ticks on the thump.
    private func play() async {
        try? await Task.sleep(for: .seconds(0.05))
        withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { phase = .up }
        try? await Task.sleep(for: .seconds(0.45))
        flameDays = moment.to
        burst = StreakBurst(kind: moment.milestone ? .milestone : .saved, from: FlameTier(days: moment.from), start: Date())
        Haptics.shared.streak(t, milestone: moment.milestone, saved: !moment.milestone)
        if t.sound { Sound.shared.streak(milestone: moment.milestone, saved: !moment.milestone) }
        // The rumble's thump lands at 72% of its length (Haptics.streak): 0.5 s, or 0.79 s for a milestone.
        try? await Task.sleep(for: .seconds(moment.milestone ? 0.79 : 0.5))
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = moment.to }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { pop = true }
        sparkAt = Date()
        Task {
            try? await Task.sleep(for: .seconds(0.14))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { pop = false }
        }
        canTap = true
        if night && moment.milestone { withAnimation(.easeOut(duration: 0.9)) { flooded = true } }
        if moment.milestone {
            try? await Task.sleep(for: .seconds(0.25))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { said = true }
        }
        try? await Task.sleep(for: .seconds(0.45))
        withAnimation(.easeOut(duration: 0.6)) { lineIn = true }
        try? await Task.sleep(for: .seconds(1.2))
        withAnimation(.easeOut(duration: 0.5)) { hint = true }
        if UserDefaults.standard.bool(forKey: "streakDemoAutoTap") {
            try? await Task.sleep(for: .seconds(2.5))
            leave()
        }
    }

    private func leave() {
        guard canTap, phase == .up else { return }
        withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) { phase = .leaving }
        Task {
            try? await Task.sleep(for: .seconds(0.42))
            onDone()
        }
    }
}

/// Small embers rising and flickering through the night look. Placed by index, so they don't jump on a redraw.
struct Embers: View {
    let color: Color
    var count = 38

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { gc, size in
                let time = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                for i in 0..<count {
                    let r = { (k: Double) in (sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                    let speed = 0.05 + 0.08 * r(1), phase = r(2), s = 2 + 3.5 * r(3)
                    let q = (time * speed + phase).truncatingRemainder(dividingBy: 1)
                    let x = size.width * r(4) + 16 * sin(time * (0.6 + r(5)) + phase * 6)
                    let y = size.height * (1.05 - q * 1.15)
                    gc.opacity = sin(q * .pi) * (0.5 + 0.5 * sin(time * (6 + 6 * r(6)) + phase * 20))
                    gc.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)),
                            with: .color(i % 3 == 0 ? .white : color))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: The streak-lost sheet (frame `Streak/lost`)

/// Once, over Today, after the check-in that settled it. Says what happened, keeps the best, offers Start again.
/// Look A: the flame goes out slowly, the number rolls to 0, and Start again strikes a spark before it closes.
/// Look B: calm, as drawn on the board (a grey flame, "41 → 0"), with the best streak kept lit underneath.
struct StreakLostSheet: View {
    let from: Int
    let best: Int
    /// The two days missed in a row, by name ("Monday", "Tuesday").
    let missed: [String]
    let t: Tuning
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = Date()
    @State private var shown: Int
    @State private var relitAt: Date?
    @State private var bestIn = false

    init(from: Int, best: Int, missed: [String], t: Tuning) {
        self.from = from
        self.best = best
        self.missed = missed
        self.t = t
        _shown = State(initialValue: from)
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if t.lostLook == 0 { goesOut } else { calm }
            }
            .frame(height: 120)
            .padding(.top, 30)
            Text("Your \(from)-day streak ended")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .padding(.top, 10)
            VStack(spacing: 8) {
                Text("You missed \(missed.joined(separator: " and ")). Missing 2 days in a row starts it over.")
                Text("Your best stays at \(best) days. Do something for a friend today to start a new one.")
            }
            .font(.system(size: 15))
            .foregroundStyle(Palette.inkSoft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            Spacer(minLength: 16)
            Button(action: startAgain) {
                Text("Start again today")
                    .font(.system(size: 17, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .foregroundStyle(Palette.cream)
                    .background(Capsule().fill(Palette.maroon))
            }
            .buttonStyle(.plain)
            .disabled(relitAt != nil)
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 26)
        .presentationDetents([.height(450)])
        .presentationDragIndicator(.visible)
        .task { await play() }
    }

    /// Look A: the flame, lit as it was, goes out; the number rolls down; grey smoke curls up.
    private var goesOut: some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            let e = reduceMotion ? 9 : tl.date.timeIntervalSince(opened)
            let r = relitAt.map { tl.date.timeIntervalSince($0) }
            let fade = r.map { 1 - 0.8 * smooth($0, 0.05, 0.45) } ?? smooth(e, 0.7, 2.0)
            HStack(spacing: 10) {
                LivingFlame(days: r == nil ? from : 1, still: reduceMotion, perfectMonth: false, burst: nil, t: t, size: 64, fade: fade)
                    .overlay {
                        ZStack {
                            ForEach(0..<2, id: \.self) { i in
                                let q = smooth(e, 1.1 + 0.45 * Double(i), 3.0 + 0.45 * Double(i))
                                if q > 0 && q < 1 && r == nil && !reduceMotion {
                                    Wisp().fill(Palette.inkSoft.opacity(0.45))
                                        .frame(width: 7, height: 34)
                                        .rotationEffect(.degrees(Double(i) * 30 - 12 + 12 * sin(q * 5)))
                                        .offset(x: -6 + 12 * Double(i) + 8 * sin(q * 4 + Double(i)), y: -30 - 46 * q)
                                        .opacity(sin(q * .pi) * 0.8)
                                }
                            }
                            if let relitAt {
                                ParticleBurst(origin: CGPoint(x: 120, y: 92), count: 14, power: 60,
                                              colors: [FlameTier.starter.glow, .white, Palette.gold])
                                    .id(relitAt)
                            }
                        }
                        .frame(width: 240, height: 200)
                    }
                Text("\(shown)")
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(shown)))
                    .foregroundStyle(Palette.ink.opacity(0.85 - 0.4 * fade))
            }
        }
    }

    /// Look B: the board's drawing, still, with the best streak kept lit below it.
    private var calm: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                LivingFlame(days: from, still: true, mood: .out, perfectMonth: false, burst: nil, t: t, size: 34)
                Text("\(from) → 0")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft.opacity(0.7))
            }
            HStack(spacing: 6) {
                LivingFlame(days: best, still: reduceMotion, perfectMonth: false, burst: nil, t: t, size: 18)
                Text("Best · \(best) days").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 14).frame(height: 36)
            .glassEffect(.regular, in: Capsule())
            .overlay { Glint(still: reduceMotion).clipShape(Capsule()) }
            .shadow(color: FlameTier(days: best).glow.opacity(0.35), radius: 10)
            .opacity(bestIn ? 1 : 0)
            .offset(y: bestIn ? 0 : 10)
        }
    }

    private func play() async {
        if t.lostLook == 0 {
            guard !reduceMotion else { shown = 0; return }
            try? await Task.sleep(for: .seconds(0.7))
            Haptics.shared.streakOut(t)
            if t.sound { Sound.shared.streakOut() }
            try? await Task.sleep(for: .seconds(0.6))
            withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { shown = 0 }
            if UserDefaults.standard.bool(forKey: "streakDemoAutoTap") {
                try? await Task.sleep(for: .seconds(2.2))
                startAgain()
            }
        } else {
            Haptics.shared.setAside(t)
            try? await Task.sleep(for: .seconds(0.5))
            Haptics.shared.starLand(t, 4)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { bestIn = true }
        }
    }

    private func startAgain() {
        guard t.lostLook == 0, !reduceMotion else { Haptics.shared.overDrop(t); dismiss(); return }
        relitAt = Date()
        Haptics.shared.streakRelight(t)
        if t.sound { Sound.shared.streakRelight() }
        Task {
            try? await Task.sleep(for: .seconds(1.0))
            dismiss()
        }
    }
}

/// A slow shine that sweeps across now and then, like light on glass.
struct Glint: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(paused: still)) { tl in
            let ph = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.2) / 1.1
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 40)
                    .rotationEffect(.degrees(18))
                    .offset(x: -50 + (geo.size.width + 100) * ph)
                    .opacity(still || ph > 1 ? 0 : 1)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: The streak panel (prototype only): hold the streak chip, or the drawer's "Streak moments"

enum StreakPlay { case up, milestone(Int), lost, ring }

/// Takes no inputs: it reads the one Tuning and the chrome from the environment, so nothing outside it rebuilds it
/// (see PanelActions).
struct StreakLab: View {
    @Environment(Tuning.self) private var tuning
    @Environment(ChromeModel.self) private var chrome

    var body: some View {
        @Bindable var t = tuning
        NavigationStack {
            Form {
                Section {
                    Button("Streak goes up · \(t.streakDays) → \(t.streakDays + 1)") { play(.up) }
                    Button("Milestone · 7 days (grows orange)") { play(.milestone(7)) }
                    Button("Milestone · 30 days (grows gold)") { play(.milestone(30)) }
                    Button("Milestone · 100 days (grows blue)") { play(.milestone(100)) }
                    Button("Milestone · 365 days (grows violet)") { play(.milestone(365)) }
                    Button("Milestone · 14 days (same colour)") { play(.milestone(14)) }
                    Button("Streak lost sheet") { play(.lost) }
                    Button("The month ring arrives") { play(.ring) }
                } header: {
                    Text("Play a moment")
                } footer: {
                    Text("Tap anywhere to send the flame back to the chip. Doing everything on Today plays it too, after the all-clear.")
                }
                Section {
                    Picker("Line", selection: $t.lineMode) {
                        Text("Mix ★").tag(LineMode.mix)
                        Text("What you did").tag(LineMode.about)
                        Text("General").tag(LineMode.general)
                    }
                    .pickerStyle(.segmented)
                    if t.lineMode != .general {
                        Picker("What it counted as", selection: $t.lineKind) {
                            ForEach(CatchUpKind.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    let line = StreakLines.line(day: t.streakDays + 1, mode: t.lineMode, kind: t.lineKind)
                    Text(line.author.map { "“\(line.text)” \($0)" } ?? line.text)
                        .font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("The line when it goes up")
                } footer: {
                    Text("A new line each day. The same line never shows 2 days in a row. The mix takes turns: a stat about a friend, what you did, then a general line or a quote. A milestone gets its own quote.")
                }
                Section {
                    // One row each, so "Waiting on yesterday" fits in full.
                    Picker("Chip", selection: $t.chipState) {
                        Text("Going").tag(0)
                        Text("Warning").tag(1)
                        Text("Waiting on yesterday").tag(2)
                        Text("No streak").tag(3)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if t.chipState == 1 {
                        Picker("Why", selection: $t.warnWhy) {
                            Text("Missed yesterday").tag(0)
                            Text("Open after 6pm").tag(1)
                        }
                        .pickerStyle(.segmented)
                        Picker("Time left", selection: $t.warnLeftMinutes) {
                            Text("8 h").tag(480)
                            Text("2 h").tag(120)
                            Text("1 h").tag(60)
                            Text("30 min").tag(30)
                            Text("10 min").tag(10)
                        }
                        .pickerStyle(.segmented)
                        Picker("Last hour", selection: $t.warnGrey) {
                            Text("Fights to stay lit ★").tag(false)
                            Text("Stays grey").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle("Perfect month (ring)", isOn: $t.perfectMonth)
                    Stepper("Streak: \(t.streakDays) days", value: $t.streakDays, in: 0...999)
                } header: {
                    Text("The chip, live")
                } footer: {
                    Text(chipNote(t))
                }
                Section {
                    variant("Warning words", $t.warnLook, ["Pill ★", "In chip", "By title", "Bubble"],
                            ["Every 20 seconds a pill takes the slot under the days for 5 seconds, then steps away (more often in the last hour). Tap it to hide it.",
                             "The chip says the time left in red. Tap the chip for the full words under it.",
                             "Two small lines right of the title, all the time.",
                             "Every 20 seconds the words hang under the chip for 5 seconds, over Today (more often in the last hour)."])
                    variant("Streak goes up", $t.momentLook, ["Glass", "Night", "Glass + night ★"],
                            ["Today dims under frosted glass; the flame grows in one of Today's bubbles.",
                             "A dark sky with embers; a milestone floods the screen with the new colour.",
                             "Glass every day (quick and bright), night only for milestones, so they feel rare."])
                    variant("Month ring", $t.ringLook, ["Plain", "Glint ★"],
                            ["The thin white-gold ring and two wisps.",
                             "The same, with a glint running round the ring."])
                    variant("Lost sheet", $t.lostLook, ["Goes out ★", "Best stays"],
                            ["The flame goes out, the number rolls to 0, Start again strikes a spark.",
                             "Calm, as on the board, with your best kept lit below."])
                } header: {
                    Text("Variants (★ Claude's pick)")
                }
            }
            .accessibilityIdentifier("panel")
            .navigationTitle("Streak moments")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func chipNote(_ t: Tuning) -> String {
        switch t.chipState {
        case 1: "Calm, with a gust or a throb every 6 to 12 seconds. From 2 hours left it looks unwell and pulses. From 1 hour left the wind comes in and it starts to go out, most in the last 10 minutes. Pick how the words show under Variants."
        case 2: "Yesterday still needs answers. The flame rests, faded, until you answer them. The pill under the days says what to answer."
        case 3: "A faded flame and 0."
        default: "Keep this panel half open and watch the chip at the top."
        }
    }

    private func play(_ p: StreakPlay) {
        chrome.showStreakLab = false
        Task {
            try? await Task.sleep(for: .seconds(0.45))
            chrome.panelActions.streakPlay(p)
        }
    }

    private func variant(_ title: String, _ value: Binding<Int>, _ names: [String], _ notes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Picker(title, selection: value) {
                ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(notes[min(value.wrappedValue, notes.count - 1)]).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

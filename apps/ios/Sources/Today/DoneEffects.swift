import NudgeUI
import SwiftUI

/// The done moment over Today (spec F3 and F7), from the motion prototype: where a bubble is done, stars and sparks
/// burst out and the stars it earned fly up to the stars chip, each landing with a tick; Kept your word's second beat
/// bursts bigger, in gold. The friend's face shows there too, lit up: they got some of your light, and the stars are
/// yours (spec 019). With Reduce Motion on only the haptics and the lit face play. The header counts up as each star
/// lands (the prototype's): it shows the store's total less what is still on its way (`owed`).
@MainActor @Observable final class DoneEffects {
    struct Burst: Identifiable {
        let id = UUID()
        let origin: CGPoint
        let big: Bool
    }

    struct Star: Identifiable {
        let id = UUID()
        let from: CGPoint
        let delay: Double
        /// How high it arcs above the straight line, in points.
        let lift: CGFloat
        let index: Int
        /// Its part of the stars it carries, added to the header's count as it lands.
        let share: Int
    }

    /// The friends a done bubble was for, lit up where it was.
    struct Lit: Identifiable {
        let id = UUID()
        let bubbleId: String
        let origin: CGPoint
        let people: [Bubble.Person]
    }

    private(set) var bursts: [Burst] = []
    private(set) var lit: [Lit] = []
    private(set) var stars: [Star] = []
    /// When a star last landed: the chip's star glows brighter and grows a little, then settles.
    private(set) var landedAt: Date?
    /// Stars a moment has added to the store's total that haven't set off yet.
    private var unsent = 0
    private var owing = 0
    /// Kept your word's beats still waiting for their gold pill, with the stars each will send: called off if Today
    /// closes or Undo comes first.
    private var waiting: [UUID: (task: Task<Void, Never>, stars: Int)] = [:]
    /// When the last Kept your word beat set going plays its gold burst and stars: the all-clear moment waits for it
    /// (spec F3). Nil once called off.
    private(set) var bonusBeat: ContinuousClock.Instant?
    /// A sheet is over Today, or still sliding away: a moment waits, so its burst isn't hidden behind the sheet that
    /// was answered.
    private(set) var behindSheet = false
    private var sliding: Task<Void, Never>?
    /// The moments waiting for that, in order. `stars` is what each will send, less anything the server didn't pay.
    /// `point` is asked for as it plays: the board may move the bubble meanwhile.
    private var held:
        [(
            moment: TodayStore.Moment, people: [Bubble.Person], point: () -> CGPoint, reduceMotion: Bool, stars: Int,
            goldAt: Instant
        )] = []
    /// The bubbles as last drawn, and the day they were on.
    @ObservationIgnored private var drawn: (day: String?, bubbles: [Bubble]) = (nil, [])
    /// The newest moment `drawing` was given.
    @ObservationIgnored private var newest: UUID?
    /// The bubble of a moment that came in behind a sheet, for the turn before it's played (and so held).
    @ObservationIgnored private var arriving: String?
    private typealias Instant = ContinuousClock.Instant
    /// When the last done burst played: the gold one that goes with it never lands on top of it.
    private var lastDone: Instant?

    /// Stars already in the store's total that haven't landed in the chip yet: the header leaves them out.
    var owed: Int { unsent + stars.reduce(0) { $0 + $1.share } }

    /// A moment has just moved the store's total: until its stars land, the header doesn't count them. Called as the
    /// moment arrives, before it plays (which waits a turn for the bubble's last place), so the count never jumps
    /// ahead. Stars that never set off (the moment didn't play) are counted again after a moment.
    func owe(_ moment: TodayStore.Moment, reduceMotion: Bool) {
        // Stars the total doesn't have (an older answer's bonus) aren't held back: the count would drop, then climb.
        guard !reduceMotion, moment.counted else { return }
        switch moment.kind {
        case .done(let earned): unsent += max(earned, 0)
        case .keptYourWord(let bonus): unsent += max(bonus, 0)
        }
        countSoon()
    }

    /// Stars that haven't set off a while from now never will: the header counts them. Not while a moment waits for its
    /// sheet, which starts this again as it plays.
    private func countSoon() {
        owing += 1
        let turn = owing
        Task {
            try? await Task.sleep(for: NudgeMotion.bonusDelay + .seconds(1))
            if owing == turn, held.isEmpty { unsent = 0 }
        }
    }

    /// A sheet opened over Today or closed. What waited for it plays once it has slid out of sight.
    func sheet(open: Bool) {
        sliding?.cancel()
        if open { behindSheet = true }
        guard !open, behindSheet else { return }
        sliding = Task {
            try? await Task.sleep(for: NudgeMotion.sheetAway)
            // Another sheet opened, even as this wait ended.
            guard !Task.isCancelled else { return }
            behindSheet = false
            arriving = nil
            let ready = held
            held = []
            if !ready.isEmpty { countSoon() }
            for next in ready {
                play(
                    next.moment, with: next.people, stars: next.stars, goldAt: next.goldAt, at: next.point(),
                    reduceMotion: next.reduceMotion
                )
            }
        }
    }

    /// The bubbles to draw: one marked done from a sheet stays where it was until the sheet has slid away, so it leaves
    /// as its stars burst out of it. `moment` is the store's newest, which plays a turn after its bubble leaves the
    /// board; the store keeps it, so an old one doesn't count.
    func drawing(_ bubbles: [Bubble], on day: String, moment: TodayStore.Moment?) -> [Bubble] {
        if moment?.id != newest {
            newest = moment?.id
            arriving = behindSheet ? moment?.bubbleId : nil
        }
        var all = bubbles
        if behindSheet, drawn.day == day {
            let staying = Set(held.map(\.moment.bubbleId) + [arriving].compactMap(\.self)).subtracting(all.map(\.id))
            for (at, bubble) in drawn.bubbles.enumerated() where staying.contains(bubble.id) {
                all.insert(bubble, at: min(at, all.count))
            }
        }
        drawn = (day, all)
        return all
    }

    /// A moment from Today's store, at `point` in Today's space: where the bubble was, or the board's middle. Behind a
    /// sheet it waits. `people` are the faces of the moment's friends.
    func play(
        _ moment: TodayStore.Moment, with people: [Bubble.Person] = [], at point: @autoclosure @escaping () -> CGPoint,
        reduceMotion: Bool
    ) {
        arriving = nil
        let stars =
            switch moment.kind {
            case .done(let earned): earned
            case .keptYourWord(let bonus): bonus
            }
        // In step with the gold pill, which slides in this long after the done pill.
        let goldAt = Instant.now + NudgeMotion.bonusDelay
        guard !behindSheet else { return held.append((moment, people, point, reduceMotion, stars, goldAt)) }
        play(moment, with: people, stars: stars, goldAt: goldAt, at: point(), reduceMotion: reduceMotion)
    }

    private func play(
        _ moment: TodayStore.Moment, with people: [Bubble.Person], stars: Int, goldAt: Instant, at point: CGPoint,
        reduceMotion: Bool
    ) {
        switch moment.kind {
        case .done:
            lastDone = .now
            DoneHaptics.shared.play(.didIt)
            light(up: people, for: moment.bubbleId, at: point)
            guard !reduceMotion else { return }
            burst(at: point, big: false)
            send(
                stars, counted: moment.counted, from: point, pieces: StarFlight.pieces(for: stars),
                delay: NudgeMotion.Done.starDelay)
        case .keptYourWord:
            let beat = UUID()
            let at = max(goldAt, lastDone.map { $0 + NudgeMotion.bonusDelay } ?? goldAt)
            bonusBeat = at
            waiting[beat] = (
                Task {
                    do { try await Task.sleep(until: at, clock: .continuous) } catch { return }
                    waiting[beat] = nil
                    DoneHaptics.shared.play(.keptYourWord)
                    guard !reduceMotion else { return }
                    burst(at: point, big: true)
                    send(
                        stars, counted: moment.counted, from: point, pieces: NudgeMotion.Done.bonusPieces,
                        delay: NudgeMotion.Done.bonusStarDelay)
                }, moment.counted ? stars : 0
            )
        }
    }

    /// Today has closed, or another pill took the place of the one a Kept your word beat waits for: that beat doesn't
    /// play, and its stars count in the header at once. One behind a sheet still plays: its pill can time out there.
    func stop() {
        for beat in waiting.values { beat.task.cancel() }
        let calledOff = waiting.values.reduce(0) { $0 + $1.stars }
        waiting = [:]
        unsent = max(unsent - calledOff, 0)
        bonusBeat = nil
    }

    /// The store's total went down. Behind a sheet that's the server paying less than the bubble showed: the moment still
    /// plays, with the stars it was paid. Otherwise the stars still flying are for nothing; the friend stays lit, as they
    /// were reached whatever it paid (spec 019).
    func fell(by drop: Int) {
        guard let last = held.lastIndex(where: { $0.moment.counted && $0.stars > 0 }) else { return dropStars() }
        let less = min(drop, held[last].stars)
        held[last].stars -= less
        unsent = max(unsent - less, 0)
    }

    /// Bubbles back on the board (a save refused): what waits behind the sheet for them doesn't play, and nobody stays
    /// lit for them.
    func cameBack(_ bubbles: Set<String>) {
        lit.removeAll { bubbles.contains($0.bubbleId) }
        held.removeAll {
            guard bubbles.contains($0.moment.bubbleId) else { return false }
            if $0.moment.counted { unsent = max(unsent - $0.stars, 0) }
            return true
        }
    }

    /// Today has closed or another tab took its place, or the stars went back (Undo, a refused save): nothing still
    /// waiting plays, stars in flight and bursts go, so no landing ticks play out of sight (from CodeRabbit), and the
    /// header shows the store's total. Today stays mounted under the other tabs (spec 009).
    func clear() {
        dropStars()
        lit = []
    }

    private func dropStars() {
        stop()
        held = []
        stars = []
        bursts = []
        unsent = 0
    }

    func landed(_ star: Star) {
        DoneHaptics.shared.play(.starLanded(star.index))
        landedAt = .now
        // The header's number rolls up by this star's share.
        withAnimation(.snappy(duration: 0.15)) { stars.removeAll { $0.id == star.id } }
    }

    private func burst(at point: CGPoint, big: Bool) {
        let burst = Burst(origin: point, big: big)
        bursts.append(burst)
        Task {
            try? await Task.sleep(for: NudgeMotion.Done.burstLife)
            bursts.removeAll { $0.id == burst.id }
        }
    }

    private func light(up people: [Bubble.Person], for bubbleId: String, at point: CGPoint) {
        guard !people.isEmpty else { return }
        let new = Lit(bubbleId: bubbleId, origin: point, people: people)
        lit.append(new)
        Task {
            try? await Task.sleep(for: NudgeMotion.Done.litLife)
            lit.removeAll { $0.id == new.id }
        }
    }

    /// `counted`: the store's total has these stars, so each carries its share of the count; otherwise they only fly.
    private func send(_ amount: Int, counted: Bool, from point: CGPoint, pieces: Int, delay: Double) {
        guard amount > 0 else { return }
        if counted { unsent = max(unsent - amount, 0) }
        let scatter = NudgeMotion.Done.starScatter
        let batch = (0..<pieces).map { i in
            Star(
                from: CGPoint(
                    x: point.x + .random(in: -scatter...scatter), y: point.y + .random(in: -scatter...scatter)),
                delay: delay + Double(i) * NudgeMotion.Done.starGap, lift: .random(in: NudgeMotion.Done.starLift),
                index: i, share: counted ? StarFlight.share(of: amount, piece: i, of: pieces) : 0)
        }
        stars += batch
        // A star that never lands (the stars chip not laid out, the flight cut short) stops holding the count back once
        // the last should have landed.
        let ids = Set(batch.map(\.id))
        let last = delay + Double(pieces) * NudgeMotion.Done.starGap + NudgeMotion.Done.starFlight + 0.5
        Task {
            try? await Task.sleep(for: .seconds(last))
            stars.removeAll { ids.contains($0.id) }
        }
    }
}

/// How many stars fly up for what was earned: one for every 5, at least 3 and at most 8.
enum StarFlight {
    /// What the `piece`th of `pieces` flying stars adds to the count: an equal part, the last one the rest, so together
    /// they add up to `amount` (the prototype's).
    static func share(of amount: Int, piece: Int, of pieces: Int) -> Int {
        let part = amount / max(pieces, 1)
        return piece == pieces - 1 ? amount - part * (pieces - 1) : part
    }

    static func pieces(for stars: Int) -> Int {
        typealias D = NudgeMotion.Done
        return min(D.maxPieces, max(D.minPieces, stars / D.starsPerPiece))
    }
}

/// Draws `DoneEffects` over Today, flying stars up to `target`, the stars chip's centre (nil before it's laid out).
struct DoneEffectsLayer: View {
    let effects: DoneEffects
    let target: CGPoint?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(effects.lit) { LitFaces(people: $0.people).position($0.origin) }
            ForEach(effects.bursts) { burst in
                ParticleBurst(origin: burst.origin, big: burst.big)
                Shockwave(origin: burst.origin, big: burst.big)
            }
            if let target {
                ForEach(effects.stars) { star in
                    FlyingStar(star: star, to: target) { effects.landed(star) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The friends' faces with your light on them: they glow gold for a moment, then fade.
private struct LitFaces: View {
    let people: [Bubble.Person]
    @State private var isLit = false
    @State private var isGone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: -NudgeSpace.m) {
            ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                FriendFace(name: person.name, photo: person.photo, size: 64)
                    // A lit face isn't black in dark mode, the same as in setup.
                    .environment(\.colorScheme, .light)
                    .overlay(Circle().strokeBorder(NudgeColor.goldLight, lineWidth: 3))
            }
        }
        .shadow(color: NudgeColor.gold, radius: isLit ? 24 : 0)
        .scaleEffect(isLit || reduceMotion ? 1 : 0.6)
        .opacity(isLit && !isGone ? 1 : 0)
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : NudgeMotion.settle) { isLit = true }
            do { try await Task.sleep(for: NudgeMotion.Done.litFade) } catch { return }
            withAnimation(.easeIn(duration: 0.25)) { isGone = true }
        }
    }
}

/// Stars and sparks that fly out, fall a little, spin, twinkle and fade.
struct ParticleBurst: View {
    let origin: CGPoint
    let big: Bool
    @State private var start = Date.now
    /// Made once: a redraw of the screen around it keeps the same particles in flight.
    @State private var particles: [Particle]

    private struct Particle {
        let angle: Double, speed: Double, size: CGFloat, spin: Double, life: Double, star: Bool, color: Int
        let twinkle: Double
    }

    init(origin: CGPoint, big: Bool) {
        self.origin = origin
        self.big = big
        let count = big ? NudgeMotion.Done.bigBurstCount : NudgeMotion.Done.burstCount
        _particles = State(initialValue: Self.make(count, big: big))
    }

    private static func make(_ count: Int, big: Bool) -> [Particle] {
        (0..<count).map { i in
            Particle(
                angle: Double(i) / Double(count) * 2 * .pi + .random(in: -0.25...0.25), speed: .random(in: 0.55...1),
                size: .random(in: NudgeMotion.Done.pieceSize), spin: .random(in: -6...6), life: .random(in: 0.8...1.3),
                star: i % 3 != 0,
                color: i % (big ? 3 : 2), twinkle: .random(in: 0...6))
        }
    }

    var body: some View {
        let power = big ? NudgeMotion.Done.bigBurstPower : NudgeMotion.Done.burstPower
        TimelineView(.animation) { timeline in
            Canvas { context, _ in
                let t = timeline.date.timeIntervalSince(start)
                context.addFilter(.shadow(color: NudgeColor.sparkle.opacity(0.8), radius: 4))
                for p in particles where t < p.life {
                    let k = t / p.life
                    let travel = power * CGFloat(p.speed) * CGFloat(1 - pow(1 - min(t / NudgeMotion.Done.flyOut, 1), 3))
                    var c = context
                    c.translateBy(
                        x: origin.x + cos(p.angle) * travel,
                        y: origin.y + sin(p.angle) * travel + NudgeMotion.Done.fall * CGFloat(t * t))
                    c.rotate(by: .radians(p.spin * t))
                    let size = p.size * CGFloat(1 - 0.4 * k)
                    c.scaleBy(x: size, y: size)
                    c.opacity = (1 - k) * (0.65 + 0.35 * sin(t * 28 + p.twinkle))
                    c.fill(p.star ? Self.star : Self.dot, with: .color(Self.colors[p.color]))
                }
            }
        }
    }

    /// Gold and white; the big burst adds light gold.
    private static let colors = [NudgeColor.gold, NudgeColor.sparkle, NudgeColor.goldLight]
    /// One unit-sized star and spark, drawn scaled, so a frame makes no new shapes.
    private static let dot = Path(ellipseIn: CGRect(x: -0.25, y: -0.25, width: 0.5, height: 0.5))
    private static let star: Path = {
        var path = Path()
        for i in 0..<10 {
            let r = i.isMultiple(of: 2) ? 0.5 : 0.5 / 2.3
            let a = Double(i) * .pi / 5 - .pi / 2
            let point = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }()
}

/// A ring pushing out from the burst and fading.
private struct Shockwave: View {
    let origin: CGPoint
    let big: Bool
    @State private var out = false

    var body: some View {
        Circle()
            .stroke(big ? NudgeColor.gold : NudgeColor.sparkle, lineWidth: out ? 1 : NudgeMotion.Done.ringLine)
            .frame(width: NudgeMotion.Done.ringSize, height: NudgeMotion.Done.ringSize)
            .scaleEffect(out ? NudgeMotion.Done.ringGrowth : 0.3)
            .opacity(out ? 0 : 0.9)
            .position(origin)
            .onAppear { withAnimation(.easeOut(duration: NudgeMotion.Done.shockwave)) { out = true } }
    }
}

/// One star flying on an arc from where it burst to the stars chip.
private struct FlyingStar: View {
    let star: DoneEffects.Star
    let to: CGPoint
    let onLand: () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        // The header chip's star, at the chip's size, so it lands as the star it joins.
        RainbowStar(size: 20, relativeTo: .callout)
            .shadow(color: NudgeColor.sparkle, radius: 3)
            .modifier(Arc(progress: progress, from: star.from, to: to, lift: star.lift))
            .opacity(progress >= 1 ? 0 : 1)
            .task {
                // Gone before it lands (Today closed): no tick.
                do {
                    try await Task.sleep(for: .seconds(star.delay))
                    withAnimation(.easeIn(duration: NudgeMotion.Done.starFlight)) { progress = 1 }
                    try await Task.sleep(for: .seconds(NudgeMotion.Done.starFlight))
                } catch { return }
                onLand()
            }
    }

    /// Moves along a curve from `from` to `to` as `progress` goes from 0 to 1, swelling midway.
    private struct Arc: GeometryEffect {
        var progress: CGFloat
        let from: CGPoint
        let to: CGPoint
        let lift: CGFloat

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            let control = CGPoint(x: (from.x + to.x) / 2 + lift * 0.4, y: min(from.y, to.y) - lift)
            let t = progress
            let u = 1 - t
            let x = u * u * from.x + 2 * u * t * control.x + t * t * to.x
            let y = u * u * from.y + 2 * u * t * control.y + t * t * to.y
            let scale = 1 + 0.5 * sin(t * .pi) - 0.4 * t
            return ProjectionTransform(
                CGAffineTransform(translationX: x - size.width / 2, y: y - size.height / 2).scaledBy(x: scale, y: scale)
            )
        }
    }
}

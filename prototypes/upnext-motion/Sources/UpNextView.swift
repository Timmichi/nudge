import SwiftUI

@main
struct UpNextMotionApp: App {
    @State private var tuning = Tuning()

    var body: some Scene {
        WindowGroup {
            UpNextView(resetTuning: { tuning = Tuning() })
                .environment(tuning)
                .preferredColorScheme(.light)
        }
    }
}

/// The phases of the all-clear moment (F3).
enum AllClearPhase { case bloom, collapse, blink, settled }

struct Celebration {
    let friend: String
    let bonus: Int?
    var secondBeat = false
    var jumping = false
}

struct UndoInfo {
    let bubble: Bubble
    let index: Int
    let text: String
    let stars: Int
}

struct Burst: Identifiable {
    let id = UUID()
    let origin: CGPoint
    let big: Bool
}

struct UpNextView: View {
    let resetTuning: () -> Void

    @Environment(Tuning.self) private var t
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var fps = FPSCounter()
    @StateObject private var sim = Sim()

    @State private var bubbles = Bubble.samples
    @State private var heldID: UUID?
    @State private var dragPoint: CGPoint?
    /// Where the finger was when the bubble lifted: drops only respond once it has moved away,
    /// so picking up a bubble near an edge can't land it on a drop by accident.
    @State private var pickedUpAt: CGPoint?
    /// Drops only arm once the bubble has been carried clear of every drop, so letting go right after
    /// picking it up (or picking it up on top of one) never triggers anything.
    @State private var armed = false
    /// The bubble whose tap menu is open.
    @State private var menuFor: UUID?
    /// Lifted already on an action, in "hold to activate" mode: which one, and how far along.
    @State private var dwellDrop: Drop?
    @State private var dwellProgress: CGFloat = 0
    /// Where the bubble's centre was relative to the finger when it was picked up, so it moves with
    /// the finger from that spot instead of jumping to sit under it.
    @State private var grabOffset: CGSize = .zero
    @State private var hovered: Drop?
    @State private var stars = 45
    @State private var undo: UndoInfo?
    @State private var celebration: Celebration?
    @State private var allClear: AllClearPhase?
    @State private var doneFriends: [String] = []
    @State private var flameKick = false
    @State private var streakBurst: StreakBurst?
    @State private var starBoostAt: Date?
    @State private var showTuning = false
    @State private var lastHoldEnd = Date.distantPast
    @State private var shakeAmount: CGFloat = 0
    @State private var shakeTravel: CGFloat = 0
    @State private var jolt = false
    @State private var orbit = 0.0
    @State private var orbitRadius: CGFloat = 0
    @State private var hintVisible = false
    /// True while a hold is in progress. It resets on its own if iOS cancels the gesture,
    /// which is how a cancelled hold is cleaned up instead of leaving the screen stuck.
    @GestureState private var holding = false

    // Scrolling the strip (the physics in Sim does the moving)
    @State private var scrolling = false
    /// The left-to-right order of the bubbles. It's rebuilt by least movement when bubbles come and go,
    /// so each one takes the nearest open spot instead of crossing the screen.
    @State private var stripIDs: [UUID] = []

    // A squash on lift and release
    @State private var wobbles: [UUID: Int] = [:]

    // Stars flying into the count, and bursts
    @State private var starChip = CGRect.zero
    @State private var areaFrame = CGRect.zero
    @State private var flying: [FlyingStar] = []
    @State private var pendingShares: [UUID: (Int, Int)] = [:]
    @State private var bursts: [Burst] = []

    /// Most important first: what costs a strike tonight, then more stars.
    private var ordered: [Bubble] {
        bubbles.sorted { ($0.costsStrikeTonight ? 1 : 0, $0.stars) > ($1.costsStrikeTonight ? 1 : 0, $1.stars) }
    }
    /// Four or fewer sit still in a fixed cluster; five or more become a strip you can scroll.
    private var usesGlobe: Bool { ordered.count > 4 && !t.stressTen }
    /// The bubbles in strip order. A bubble not yet placed (just added) goes at the end until rearranged.
    private var strip: [Bubble] {
        let byID = Dictionary(uniqueKeysWithValues: bubbles.map { ($0.id, $0) })
        let placed = stripIDs.compactMap { byID[$0] }
        let missing = ordered.filter { !stripIDs.contains($0.id) }
        return placed + missing
    }

    /// The first layout: the most important at the front (second from the left, biggest), then 4th on the
    /// left, 2nd and 3rd on the right, then 5th peeking in, 6th…
    private func defaultStrip() -> [UUID] {
        let o = ordered.map(\.id)
        guard o.count > 4, !t.stressTen else { return o }
        return [o[3], o[0], o[1], o[2]] + o.dropFirst(4)
    }

    /// After bubbles come or go: the most important takes the middle, and every other bubble in view
    /// takes the open spot nearest to where it is now (the path of least resistance). The rest wait
    /// off to the right, most important first.
    private func rearrange(_ size: CGSize) {
        let o = ordered
        let count = o.count > 4 && !t.stressTen ? 4 : min(o.count, t.stressTen ? 10 : 4)
        guard count > 0 else { stripIDs = []; return }
        let visible = Array(o.prefix(count))
        let globe = o.count > 4 && !t.stressTen
        let spots: [CGPoint] = globe ? (0..<4).map { sim.spot($0, at: sim.minScroll) } : (0..<count).map { slotPoint($0, size) }
        let middle = globe ? 1 : 0
        let open = Array(0..<count).filter { $0 != middle }
        let others = Array(visible.dropFirst())
        let offscreen = CGPoint(x: size.width * 1.2, y: zone(size).height * 0.5)
        func cost(_ b: Bubble, _ slot: Int) -> CGFloat {
            let p = sim.nodes[b.id]?.p ?? offscreen
            return hypot(p.x - spots[slot].x, p.y - spots[slot].y)
        }
        var best = open
        if open.count <= 5 {
            var bestCost = CGFloat.infinity
            for perm in permutations(open) {
                let c = zip(others, perm).reduce(CGFloat(0)) { $0 + pow(cost($1.0, $1.1), 2) }
                if c < bestCost { bestCost = c; best = perm }
            }
        }
        var slots = [UUID?](repeating: nil, count: count)
        slots[middle] = visible[0].id
        for (b, slot) in zip(others, best) { slots[slot] = b.id }
        stripIDs = slots.compactMap { $0 } + o.dropFirst(count).map(\.id)
    }

    private func permutations(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { i -> [[Int]] in
            var rest = items
            let first = rest.remove(at: i)
            return permutations(rest).map { [first] + $0 }
        }
    }
    private let baseSize: CGFloat = 158
    /// Room the bottom bar takes (dots, Later, Tell Nudge, tabs): the bubbles live in the space above it.
    private let bottomInset: CGFloat = 230
    private var held: Bubble? { bubbles.first { $0.id == heldID } }
    private var staged: Bool { heldID != nil || celebration != nil }
    private var hasRiskyOpen: Bool { bubbles.contains { $0.costsStrikeTonight } }

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 10) {
                Header(openCount: bubbles.count, stars: stars, flameKick: false, evening: (t.evening || t.late) && hasRiskyOpen,
                       reduceMotion: reduceMotion, flickerScale: t.flickerScale, flickerAngle: t.flickerAngle,
                       streakBurst: streakBurst, starBoostAt: starBoostAt, t: t,
                       onSettings: { showTuning = true }, onStarChip: { starChip = $0 })
                undoTab.frame(height: 40)
                ZStack(alignment: .bottom) {
                    GeometryReader { geo in area(geo.size) }
                        .coordinateSpace(name: "area")
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { areaFrame = $0 }
                    VStack(spacing: 10) {
                        if !staged { dots.frame(height: 28).transition(.opacity) }
                        BottomBar(showStrip: !staged)
                    }
                    .animation(.easeOut(duration: 0.25), value: staged)
                }
            }
            if t.showFPS { fpsBadge }
            flyingLayer
        }
        .sheet(isPresented: $showTuning) {
            TuningPanel(t: t,
                        onResetBubbles: resetBubbles,
                        onResetTuning: resetTuning,
                        onAllClear: { showTuning = false; Task { try? await Task.sleep(for: .seconds(0.4)); playAllClear() } },
                        onStreak: { demo in showTuning = false; Task { try? await Task.sleep(for: .seconds(0.4)); playStreakDemo(demo) } })
        }
        .onAppear {
            if t.showFPS { fps.start() }
            Sound.shared.setVolume(t.soundVolume)
            Sound.shared.setPlaysOnSilent(t.soundOnSilent)
        }
        .onChange(of: t.showFPS) { _, on in on ? fps.start() : fps.stop() }
        .onChange(of: t.soundVolume) { _, v in Sound.shared.setVolume(v) }
        .onChange(of: t.soundOnSilent) { _, on in Sound.shared.setPlaysOnSilent(on) }
        .task(id: flickerKey) { await flickerLoop() }
        .onChange(of: holding) { was, now in
            if was && !now {
                if let held { endHold(held) }
            }
        }
        .onAppear {
            sim.onEnd = { Haptics.shared.bump(t) }
            sim.start()
        }
        .onChange(of: reduceMotion, initial: true) { _, r in sim.floatOn = !r }
        .onChange(of: staged) { _, on in sim.staged = on }
    }

    private func sound(_ play: () -> Void) { if t.sound { play() } }

    // MARK: Bubble area

    private func area(_ size: CGSize) -> some View {
        ZStack {
            if let held {
                // The friend stands large with their name and pips at the left. The actions are drawn
                // after the bubbles, so the held bubble passes behind them and the words stay readable.
                let hold = holdSize(size)
                // Just the pills: no outline on the body, nothing at the feet (founder, 2026-11-26).
                // The soft shadow is only what grounds the friend, not a target.
                Ellipse()
                    .fill(RadialGradient(colors: [Palette.ink.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: 80))
                    .frame(width: size.width * 0.38, height: 24)
                    .position(x: size.width / 2, y: hold.height * 0.955)
                // The friend stays still; only their expression changes (Noah has happy art; the others
                // need expression art: hopeful for Show up now, glad for done, let down for Call it off).
                let happy = held.friend == "noah" && hovered != nil && hovered?.role != .aside
                ZStack {
                    Image(happy ? "noah-happy" : Friend.avatar(held.friend))
                        .resizable().scaledToFit()
                        .id(happy)
                        .transition(.opacity)
                }
                .frame(height: hold.height * 0.58)
                .animation(.easeInOut(duration: 0.2), value: happy)
                .position(x: size.width / 2, y: hold.height * 0.66)
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                FriendName(friend: held.friend)
                    .position(x: size.width * 0.17, y: hold.height * 0.7)
                    .transition(.opacity)
            }

            if t.bubbleLook == 0 {
                bubbleLayer(size)
            } else {
                GlassEffectContainer(spacing: 20) { bubbleLayer(size) }
            }

            if let held {
                let hold = holdSize(size)
                ForEach(Drop.drops(for: held), id: \.self) { drop in
                    let on = hovered == drop
                    // Grows in place (style 0, and setting aside in style 2); otherwise it jumps to the top
                    // and leaves a ghost outline here, so you can still see what you're on.
                    let jumps = on && (t.hoverStyle == 1 || (t.hoverStyle == 2 && drop.role != .aside))
                    DropView(drop: drop, hovered: on && !jumps, jump: 0, tucked: drop.role == .aside, ghost: jumps)
                        .opacity(hovered == nil || on ? 1 : 0.3)
                        .frame(width: drop.role == .aside ? nil : 200, alignment: .trailing)
                        .position(drop.role == .aside ? point(drop.spot, in: hold)
                                  : CGPoint(x: size.width - 16 - 100, y: point(drop.spot, in: hold).y))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                letGoBanner(hold)
            }

            if let id = menuFor, let b = bubbles.first(where: { $0.id == id }), let node = sim.nodes[id] {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil } }
                let r = baseSize * node.scale / 2
                let below = node.p.y < zone(size).height * 0.5
                BubbleMenu(bubble: b, act: { d in
                    withAnimation(.easeOut(duration: 0.2)) { menuFor = nil }
                    perform(d, b)
                }, edit: { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil } })
                .position(x: min(max(node.p.x, 135), size.width - 135),
                          y: below ? node.p.y + r + 110 : node.p.y - r - 110)
                .transition(.scale(scale: 0.85, anchor: below ? .top : .bottom).combined(with: .opacity))
            }

            ForEach(bursts) { b in
                ParticleBurst(origin: b.origin, count: b.big ? 44 : 22, power: b.big ? 230 : 140,
                              colors: b.big ? [Palette.gold, .white, Color(red: 1, green: 0.85, blue: 0.4)] : [Palette.gold, .white])
                Shockwave(origin: b.origin, color: b.big ? Palette.gold : .white)
            }

            if usesGlobe && sim.teaseMore && heldID == nil && celebration == nil {
                MoreHint(count: max(strip.count - 4, 0))
                    .position(x: size.width / 2, y: zone(size).height + 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            if let celebration { celebrationView(celebration, size) }
            if let allClear { allClearView(allClear, size) }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(jolt ? 1.03 : 1)
        .contentShape(Rectangle())
        .simultaneousGesture(spinGesture)
        .onChange(of: layoutKey(size), initial: true) { _, _ in feedSim(size) }
        .onChange(of: t.spinResponse, initial: true) { _, v in sim.settleResponse = v }
        .onChange(of: t.spinDamping, initial: true) { _, v in sim.settleDamping = v }
        .onChange(of: Set(bubbles.map(\.id)), initial: true) { old, new in
            if stripIDs.isEmpty || old.isEmpty || new.count > old.count + 1 {
                stripIDs = defaultStrip()
            } else {
                rearrange(size)
                sim.glide(to: sim.minScroll)
            }
        }
        .onChange(of: t.stressTen) { _, _ in stripIDs = defaultStrip() }
    }

    /// Everything the physics needs to know about the layout; when it changes, the physics is told.
    private func layoutKey(_ size: CGSize) -> String {
        "\(strip.map(\.id))-\(t.stressTen)-\(Int(size.width))x\(Int(size.height))"
    }

    private func feedSim(_ size: CGSize) {
        sim.zone = zone(size)
        sim.base = baseSize
        if usesGlobe {
            sim.fixedSlots = nil
            sim.order = strip.map(\.id)
        } else {
            let list = Array(strip.prefix(t.stressTen ? 10 : 4))
            sim.fixedSlots = Dictionary(uniqueKeysWithValues: list.enumerated().map { i, b in (b.id, (slotPoint(i, size), slotSize(i))) })
            sim.order = list.map(\.id)
        }
    }

    @ViewBuilder private func bubbleLayer(_ size: CGSize) -> some View {
        let list = usesGlobe ? strip : Array(strip.prefix(t.stressTen ? 10 : 4))
        ZStack {
            ForEach(list) { bubble in
                let isHeld = bubble.id == heldID
                let node = sim.nodes[bubble.id]
                // One view per bubble whether held or not, so a hold in progress is never torn down.
                BubbleView(bubble: bubble, size: baseSize, evening: t.evening || t.late, look: t.bubbleLook)
                    .modifier(Flatten(on: t.bubbleLook == 0))
                    .opacity(menuFor != nil ? (bubble.id == menuFor ? 1 : 0.25) : (!staged || isHeld ? 1 : t.fadeOthers))
                    .animation(.easeInOut(duration: 0.3), value: staged)
                    .gesture(holdGesture(bubble, size: size))
                    .simultaneousGesture(TapGesture().onEnded { openActions(bubble) })
                    .keyframeAnimator(initialValue: Squash(), trigger: wobbles[bubble.id] ?? 0) { content, s in
                        content.scaleEffect(x: s.x, y: s.y)
                    } keyframes: { _ in
                        KeyframeTrack(\.x) {
                            SpringKeyframe(1.08, duration: 0.09)
                            SpringKeyframe(0.95, duration: 0.12)
                            SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                        }
                        KeyframeTrack(\.y) {
                            SpringKeyframe(0.92, duration: 0.09)
                            SpringKeyframe(1.05, duration: 0.12)
                            SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                        }
                    }
                    .scaleEffect(isHeld ? heldScale : (node?.scale ?? 1))
                    .opacity(isHeld ? 1 : (node?.opacity ?? 0))
                    .position(isHeld ? (dragPoint ?? node?.p ?? .zero) : (node?.p ?? CGPoint(x: size.width / 2, y: size.height / 3)))
                    .zIndex(isHeld ? 100 : Double(node?.scale ?? 0))
                    .allowsHitTesting(isHeld || (node?.opacity ?? 0) > 0.5)
                    .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 1.35).combined(with: .opacity)))
            }
        }
    }

    /// Any bubble you pick up becomes the same comfortable size, and shrinks over a drop so the word shows.
    private var heldScale: CGFloat { 150 / baseSize * t.liftScale * (hovered == nil ? 1 : 0.5) }

    /// The top while holding: "Drag onto an action", or the action itself, "Let go: …" (magenta, dark for
    /// setting aside). A bubble that lifted already on an action waits 0.6 s there silently, then shows it.
    @ViewBuilder private func letGoBanner(_ hold: CGSize) -> some View {
        Group {
            if let hovered {
                HStack(spacing: 6) {
                    Image(systemName: hovered.icon).font(.system(size: 13, weight: .bold))
                    Text(hovered.letGo).font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 38)
                .background(Capsule().fill(hovered.role == .aside ? Palette.ink : Palette.maroon))
                .shadow(color: (hovered.role == .aside ? Palette.ink : Palette.maroon).opacity(0.4), radius: 12, y: 4)
                .id(hovered)
                .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
            } else {
                Text("Drag onto an action").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.inkSoft)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(Capsule().fill(.white.opacity(0.75)))
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: hovered)
        .position(x: hold.width / 2, y: 20)
        .allowsHitTesting(false)
    }

    /// The space above the bottom bar, where the bubbles live; and the space above the tab bar while holding.
    private func zone(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: max(size.height - bottomInset, 300)) }
    private func holdSize(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: size.height - 76) }

    // Static layout (5 or fewer, or the ten-bubble stress test), filling the space above the bar
    private static let slots: [UnitPoint] = [
        UnitPoint(x: 0.5, y: 0.46), UnitPoint(x: 0.25, y: 0.13), UnitPoint(x: 0.76, y: 0.14),
        UnitPoint(x: 0.5, y: 0.82), UnitPoint(x: 0.78, y: 0.8),
        UnitPoint(x: 0.5, y: 0.06), UnitPoint(x: 0.1, y: 0.5), UnitPoint(x: 0.9, y: 0.5),
        UnitPoint(x: 0.5, y: 0.95), UnitPoint(x: 0.5, y: 0.75),
    ]
    private func slotSize(_ index: Int) -> CGFloat { t.stressTen ? (index == 0 ? 160 : 112) : (index == 0 ? 190 : 150) }
    private func slotPoint(_ index: Int, _ size: CGSize) -> CGPoint { point(Self.slots[index % Self.slots.count], in: zone(size)) }
    private func point(_ p: UnitPoint, in size: CGSize) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    // MARK: Hold and drop (F6)

    /// Hold still for 0.3 s and the bubble lifts (with a haptic), even before the finger moves.
    /// Moving sooner is a scroll; letting go sooner is a tap (the menu).
    private func holdGesture(_ bubble: Bubble, size: CGSize) -> some Gesture {
        LongPressGesture(minimumDuration: t.holdDelay, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("area")))
            .updating($holding) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if heldID != bubble.id { beginHold(bubble) }
                if let drag { moveHeld(to: drag.location, size: size) }
            }
            .onEnded { value in
                guard case .second(true, _) = value else { return }
                endHold(bubble)
            }
    }

    private func openActions(_ bubble: Bubble) {
        guard heldID == nil, Date().timeIntervalSince(lastHoldEnd) > 0.3 else { return }
        if menuFor != nil { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil }; return }
        Haptics.shared.offDrop(t)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { menuFor = bubble.id }
    }

    private func beginHold(_ bubble: Bubble) {
        scrolling = false
        wobbles[bubble.id, default: 0] += 1
        sim.held = bubble.id
        sim.heldRadius = 75 * t.liftScale
        Haptics.shared.lift(t)
        sound { Sound.shared.lift() }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { heldID = bubble.id }
    }

    private func moveHeld(to location: CGPoint, size: CGSize) {
        if pickedUpAt == nil {
            pickedUpAt = location
            let start = sim.nodes[heldID ?? UUID()]?.p ?? location
            grabOffset = CGSize(width: start.x - location.x, height: start.y - location.y)
        }
        // Over a drop the bubble eases onto the finger, so the drop it's on is clear.
        let pull: CGFloat = hovered == nil ? 1 : 0.3
        dragPoint = CGPoint(x: location.x + grabOffset.width * pull, y: location.y + grabOffset.height * pull)
        guard let held else { return }
        let hold = holdSize(size)
        let over = Drop.drops(for: held)
            .map { d -> (Drop, CGFloat) in
                let p = point(d.spot, in: hold)
                // The body and the cloud are big targets, so they catch from further away.
                let r = d.role == .aside ? t.dropRadius : t.dropRadius * 1.4
                return (d, hypot(p.x - location.x, p.y - location.y) / r)
            }
            .filter { $0.1 < 1 }
            .min { $0.1 < $1.1 }?.0
        // Once the bubble has been clear of every action, actions respond as soon as it's over one.
        // If it lifted already on one: live right away, or hold there to activate (a bar fills).
        var near: Drop? = nil
        if armed {
            near = over
        } else if over == nil {
            armed = true
            dwellDrop = nil
        } else if t.liftOnAction == 1 {
            armed = true
            near = over
        } else if dwellDrop != over, let over {
            startDwell(over)
        }
        sim.heldPoint = dragPoint
        sim.heldRadius = 75 * t.liftScale * (near == nil ? 1 : 0.62)
        if near != hovered {
            if near != nil {
                Haptics.shared.overDrop(t)
                sound { Sound.shared.overDrop() }
            } else {
                Haptics.shared.offDrop(t)
            }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovered = near }
        }
    }

    private func startDwell(_ drop: Drop) {
        dwellDrop = drop
        dwellProgress = 0
        withAnimation(.linear(duration: t.dwellTime)) { dwellProgress = 1 }
        let id = heldID
        Task {
            try? await Task.sleep(for: .seconds(t.dwellTime))
            guard dwellDrop == drop, heldID == id, heldID != nil, !armed else { return }
            armed = true
            dwellDrop = nil
            Haptics.shared.overDrop(t)
            sound { Sound.shared.overDrop() }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovered = drop }
        }
    }

    private func endHold(_ bubble: Bubble) {
        guard heldID == bubble.id else { return }
        lastHoldEnd = Date()
        let drop = hovered
        hovered = nil
        pickedUpAt = nil
        grabOffset = .zero
        armed = false
        dwellDrop = nil
        sim.held = nil
        sim.heldPoint = nil
        perform(drop, bubble)
    }

    /// What an action does, whether it came from a drop or from the tap menu.
    private func perform(_ drop: Drop?, _ bubble: Bubble) {
        switch drop?.role {
        case .done: didIt(bubble)
        case .aside: setAside(bubble)
        case .commit, nil:
            if drop != nil {
                Haptics.shared.setAside(t)
                sound { Sound.shared.setAside() }
            }
            wobbles[bubble.id, default: 0] += 1
            withAnimation(.spring(response: t.returnResponse, dampingFraction: t.returnDamping)) {
                heldID = nil
                dragPoint = nil
            }
        }
    }

    // MARK: Actions

    private func didIt(_ bubble: Bubble) {
        guard let index = bubbles.firstIndex(of: bubble) else { return }
        let at = dragPoint ?? CGPoint(x: areaFrame.width / 2, y: areaFrame.height / 2)
        Haptics.shared.didIt(t)
        sound { Sound.shared.didIt() }
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.28)) {
            _ = bubbles.remove(at: index)
            heldID = nil
            dragPoint = nil
        }
        doneFriends.append(bubble.friend)
        showUndo(UndoInfo(bubble: bubble, index: index, text: "\(bubble.title) · done", stars: bubble.stars))
        if !reduceMotion { burst(at: at, big: false) }
        sendStars(bubble.stars, from: at, pieces: min(8, max(3, bubble.stars / 5)))
        celebrate(bubble)
        // The last thing that would cost a strike tonight is done: the streak is safe, the flame jumps.
        if bubble.costsStrikeTonight && !hasRiskyOpen {
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                playStreak(.saved)
            }
        }
    }

    private func setAside(_ bubble: Bubble) {
        guard let index = bubbles.firstIndex(of: bubble) else { return }
        Haptics.shared.setAside(t)
        sound { Sound.shared.setAside() }
        withAnimation(.easeOut(duration: 0.25)) {
            _ = bubbles.remove(at: index)
            heldID = nil
            dragPoint = nil
        }
        showUndo(UndoInfo(bubble: bubble, index: index, text: bubble.kind == .promise ? "Called off · counts as broken" : (bubble.kind == .rhythm ? "Back tomorrow" : "Dismissed"), stars: 0))
        if bubbles.isEmpty { playAllClear() }
    }

    private func burst(at p: CGPoint, big: Bool) {
        let b = Burst(origin: p, big: big)
        bursts.append(b)
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            bursts.removeAll { $0.id == b.id }
        }
    }

    /// Splits `amount` into `pieces` stars that fly from `from` (area coordinates) into the star chip.
    /// The count goes up as each one lands, with a tick and a rising note.
    private func sendStars(_ amount: Int, from: CGPoint, pieces: Int, delay: Double = 0.25) {
        guard !reduceMotion, starChip != .zero else {
            withAnimation(.snappy) { stars += amount }
            return
        }
        let global = CGPoint(x: areaFrame.minX + from.x, y: areaFrame.minY + from.y)
        var left = amount
        for i in 0..<pieces {
            let share = i == pieces - 1 ? left : amount / pieces
            left -= share
            let star = FlyingStar(from: CGPoint(x: global.x + .random(in: -24...24), y: global.y + .random(in: -24...24)),
                                  delay: delay + Double(i) * 0.06, lift: .random(in: 60...140))
            pendingShares[star.id] = (share, i)
            flying.append(star)
        }
    }

    private func land(_ star: FlyingStar) {
        if let (share, i) = pendingShares.removeValue(forKey: star.id) {
            withAnimation(.snappy(duration: 0.15)) { stars += share }
            starBoostAt = Date()
            Haptics.shared.starLand(t, i)
            sound { Sound.shared.starLand(i) }
        }
        flying.removeAll { $0.id == star.id }
    }

    private var flyingLayer: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(flying) { star in
                FlyingStarView(star: star, to: CGPoint(x: starChip.midX - 14, y: starChip.midY), duration: 0.55) { land(star) }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func celebrate(_ bubble: Bubble) {
        let bonus = bubble.kind == .promise && bubble.madeAhead ? bubble.stars / 2 : nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
            celebration = Celebration(friend: bubble.friend, bonus: bonus)
        }
        Task {
            if let bonus {
                try? await Task.sleep(for: .seconds(t.bonusDelay))
                Haptics.shared.keptBonus(t)
                sound { Sound.shared.bonus() }
                let center = CGPoint(x: areaFrame.width / 2, y: areaFrame.height * 0.42)
                if !reduceMotion { burst(at: center, big: true) }
                sendStars(bonus, from: CGPoint(x: areaFrame.width / 2, y: 40), pieces: 5, delay: 0.15)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                    celebration?.secondBeat = true
                    celebration?.jumping = !reduceMotion
                }
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { celebration?.jumping = false }
                try? await Task.sleep(for: .seconds(1.0))
            } else {
                try? await Task.sleep(for: .seconds(1.1))
            }
            withAnimation(.easeInOut(duration: 0.4)) { celebration = nil }
            if bubbles.isEmpty {
                try? await Task.sleep(for: .seconds(0.3))
                playAllClear()
            }
        }
    }

    private func celebrationView(_ c: Celebration, _ size: CGSize) -> some View {
        ZStack {
            let hold = holdSize(size)
            Image(c.friend == "noah" ? "noah-happy" : "stand-\(c.friend)")
                .resizable().scaledToFit()
                .frame(height: hold.height * 0.58)
                .offset(y: c.jumping ? -t.jumpHeight : 0)
                .position(x: size.width / 2, y: hold.height * 0.66)
            if c.secondBeat, let bonus = c.bonus {
                HStack(spacing: 8) {
                    Image(systemName: "star.fill")
                    Text("Kept your word · +\(bonus)").font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(Color(red: 0.35, green: 0.23, blue: 0))
                .padding(.horizontal, 18).frame(height: 44)
                .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.97, green: 0.84, blue: 0.45), Color(red: 0.91, green: 0.69, blue: 0.29)],
                                                          startPoint: .leading, endPoint: .trailing)))
                .shadow(color: Palette.gold.opacity(0.5), radius: 14, y: 6)
                .position(x: size.width / 2, y: 30)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: All clear (F3)

    private func playAllClear() {
        let s = t.allClearSpeed
        Haptics.shared.allClear(t)
        sound { Sound.shared.allClear(speed: s) }
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.4)) { allClear = .settled }
            return
        }
        allClear = nil
        orbit = 0
        orbitRadius = 0
        withAnimation(.spring(response: 0.9 / s, dampingFraction: 0.7)) {
            allClear = .bloom
            orbitRadius = 96
        }
        // The faces start turning slowly as they bloom out.
        withAnimation(.easeIn(duration: 1.2 / s)) { orbit = .pi / 3 }
        Task {
            try? await Task.sleep(for: .seconds(1.2 / s))
            // Gather: they swirl faster, trembling a little.
            withAnimation(.linear(duration: 0.75 / s)) { shakeTravel += 18 }
            withAnimation(.easeIn(duration: 0.4 / s)) {
                shakeAmount = t.shakeDistance * 0.3
                orbit += 1.2 * .pi
                orbitRadius = 84
            }
            try? await Task.sleep(for: .seconds(0.4 / s))
            // Collapse: they spiral into the middle, fastest at the end, and vanish into the star.
            withAnimation(.easeIn(duration: 0.35 / s)) {
                allClear = .collapse
                shakeAmount = t.shakeDistance * 0.5
                orbit += 2.4 * .pi
                orbitRadius = 0
            }
            try? await Task.sleep(for: .seconds(0.35 / s))
            shakeAmount = 0
            withAnimation(.easeOut(duration: 0.25 / s)) { allClear = .blink }
            burst(at: CGPoint(x: areaFrame.width / 2, y: areaFrame.height * 0.4), big: true)
            withAnimation(.spring(response: 0.12, dampingFraction: 0.35)) { jolt = true }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { jolt = false }
            try? await Task.sleep(for: .seconds(max(0, 0.25 / s - 0.12)))
            withAnimation(.easeOut(duration: 0.4 / s)) { allClear = .settled }
        }
    }

    private func allClearView(_ phase: AllClearPhase, _ size: CGSize) -> some View {
        var seen = Set<String>()
        let faces = (doneFriends.isEmpty ? ["sam", "noah", "mom", "priya", "leo"] : doneFriends).filter { seen.insert($0).inserted }
        let center = CGPoint(x: size.width / 2, y: size.height * 0.4)
        return ZStack {
            ForEach(Array(faces.prefix(6).enumerated()), id: \.offset) { i, friend in
                let start = Double(i) / Double(max(faces.count, 1)) * 2 * .pi - .pi / 2
                Image("head-\(friend)")
                    .resizable().scaledToFill()
                    .frame(width: 58, height: 58)
                    .clipShape(Circle())
                    .background(Circle().fill(.white).padding(-3))
                    .scaleEffect(phase == .bloom ? 1 : 0.05)
                    .opacity(phase == .bloom || phase == .collapse ? 1 : 0)
                    .modifier(Orbit(angle: start + orbit, radius: orbitRadius))
                    .modifier(Shake(amount: shakeAmount, travel: shakeTravel + CGFloat(i) * 0.3))
                    .position(center)
            }
            Image(systemName: "star.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white)
                .shadow(color: Palette.gold, radius: 24)
                .scaleEffect(phase == .blink ? 1.5 : 0.01)
                .opacity(phase == .blink ? 1 : 0)
                .position(center)
            if phase == .settled {
                VStack(spacing: 6) {
                    Text("All clear for today")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text("Nothing else is due. Later holds the rest of the week.")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.inkSoft)
                }
                .position(center)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Scrolling the strip (board section 23, Design A): weightless, with ends

    private var spinGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                guard usesGlobe, heldID == nil, Date().timeIntervalSince(lastHoldEnd) > 0.3 else { return }
                if !scrolling { scrolling = true; hintVisible = true; sim.dragBegan() }
                sim.dragChanged(-Double(v.translation.width) / t.spinDistance)
            }
            .onEnded { v in
                guard scrolling else { return }
                scrolling = false
                sim.dragEnded(velocity: -Double(v.velocity.width) / t.spinDistance)
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if !scrolling { hintVisible = false }
                }
            }
    }

    /// A quiet scroll hint instead of dots: a thin line that shows only while you scroll, then fades
    /// (the next bubble peeking in at the edge is what says there's more), and a small ↩ when you're
    /// away from the start.
    private var dots: some View {
        let n = max(strip.count, 1)
        let track: CGFloat = 64
        let thumb = track * CGFloat(min(4, n)) / CGFloat(n)
        let span = max(sim.maxScroll - sim.minScroll, 1)
        let progress = CGFloat(min(max((sim.scroll - sim.minScroll) / span, 0), 1))
        return HStack(spacing: 10) {
            if usesGlobe {
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.ink.opacity(0.12)).frame(width: track, height: 4)
                    Capsule().fill(Palette.ink.opacity(0.5)).frame(width: thumb, height: 4)
                        .offset(x: progress * (track - thumb))
                }
                .opacity(hintVisible ? 1 : 0)
                .animation(.easeOut(duration: hintVisible ? 0.15 : 0.6), value: hintVisible)
                // Back to the start only once you've reached the end.
                if atEnd {
                    Button { sim.glide(to: sim.minScroll) } label: {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 30, height: 30)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3), value: atEnd)
    }

    private var atEnd: Bool { sim.maxScroll > sim.minScroll && sim.scroll >= sim.maxScroll - 0.4
    }

    // MARK: Streak goes up (F7)

    /// Plays one streak moment on the flame, from the colour it had before the streak changed.
    private func playStreak(_ kind: StreakBurst.Kind, from: FlameTier? = nil) {
        guard !reduceMotion else { return }
        let b = StreakBurst(kind: kind, from: from ?? FlameTier(days: t.streakDays), start: Date())
        streakBurst = b
        Task {
            try? await Task.sleep(for: .seconds(b.duration + 0.1))
            if streakBurst == b { streakBurst = nil }
        }
    }

    private func playStreakDemo(_ demo: StreakDemo) {
        let from = FlameTier(days: t.streakDays)
        switch demo {
        case .saved:
            playStreak(.saved)
        case .nextDay:
            withAnimation(.snappy) { t.streakDays += 1 }
            playStreak(Milestone.isMilestone(t.streakDays) ? .milestone : .newDay, from: from)
        case .nextMilestone:
            withAnimation(.snappy) { t.streakDays = Milestone.next(after: t.streakDays) }
            playStreak(.milestone, from: from)
        }
    }

    // MARK: Streak flicker (F7)

    private var flickerKey: String { "\(t.evening)-\(t.late)-\(t.flickerInterval)-\(t.lateFlickerInterval)" }

    private func flickerLoop() async {
        while !Task.isCancelled {
            let every = t.late ? t.lateFlickerInterval : t.flickerInterval
            try? await Task.sleep(for: .seconds(every))
            guard (t.evening || t.late), hasRiskyOpen, !reduceMotion, !Task.isCancelled else { continue }
            withAnimation(.easeOut(duration: 0.2)) { flameKick = true }
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(.easeIn(duration: 0.2)) { flameKick = false }
        }
    }

    // MARK: Undo, reset, frame rate

    private var undoTab: some View {
        ZStack {
            if let undo {
                HStack(spacing: 10) {
                    Text(undo.text).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if undo.stars > 0 {
                        Text("+\(undo.stars)").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.gold)
                    }
                    Button("Undo") { undoLast() }
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(.white))
                        .foregroundStyle(Palette.ink)
                }
                .foregroundStyle(.white)
                .padding(.leading, 16).padding(.trailing, 5).frame(height: 40)
                .background(Capsule().fill(Palette.ink))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func showUndo(_ info: UndoInfo) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { undo = info }
        let id = info.bubble.id
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if undo?.bubble.id == id { withAnimation(.easeOut(duration: 0.3)) { undo = nil } }
        }
    }

    private func undoLast() {
        guard let info = undo else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            bubbles.insert(info.bubble, at: min(info.index, bubbles.count))
            stars -= info.stars
            undo = nil
            celebration = nil
            allClear = nil
        }
        if let i = doneFriends.lastIndex(of: info.bubble.friend), info.stars > 0 { doneFriends.remove(at: i) }
    }

    private func resetBubbles() {
        sim.teaseMore = true
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            bubbles = Bubble.samples
            stars = 45
            doneFriends = []
            allClear = nil
            celebration = nil
            undo = nil
        }
        sim.glide(to: sim.minScroll)
    }

    private var fpsBadge: some View {
        VStack {
            HStack {
                Spacer()
                Text("\(fps.fps) fps")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(fps.fps >= 58 ? Color.green : Color.red)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.7)))
            }
            Spacer()
        }
        .padding(.trailing, 20)
        .padding(.top, 2)
        .allowsHitTesting(false)
    }
}

import NudgeUI
import SwiftUI

/// The setup's first two screens (specs/019-first-setup): the light, the flight after it, and the landing where Nudge hops
/// out. The setup carries on when `onEnd` is called.
struct StoryArrival: View {
    private enum Part { case light, flight, earth, dive, landing, yours, hello }

    let onAccount: () -> Void
    let onSkip: () -> Void
    let onEnd: () -> Void

    @State private var part = Part.light
    @State private var flight = StoryFlight(start: .distantFuture)
    @State private var ship = StoryFlight.shipWaits
    @State private var light = StoryFlight.lightWaits
    @State private var line = ""
    @State private var out: CGFloat = 0
    @State private var worldZoom: CGFloat = 1
    @State private var bloom = Bloom()
    @State private var bursts: [Burst] = []
    @State private var play = StoryPlay()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let atEarth = StorySpot(196, 400, size: 1.5)
    private static let onGrass = StorySpot(112, 604, size: 1.25)
    static let nudge = StorySpot(196, 722)

    private struct Bloom {
        var spot = StorySpot(196, 400, size: 0.1)
        var opacity = 0.0
    }

    private struct Burst: Identifiable {
        let id = UUID()
        let at: CGPoint
        let count: Int
    }

    var body: some View {
        TimelineView(.animation(paused: part != .flight)) { time in
            scene(at: part == .flight ? time.date : nil)
        }
        .overlay { words }
        .sensoryFeedback(.impact(weight: .light), trigger: play.touches)
        .sensoryFeedback(.success, trigger: part) { _, new in new == .yours }
        .task(id: part) { await goOnWithPart() }
        .task(id: play.touches) {
            // Left alone for a while, Nudge nods off once.
            guard (try? await Task.sleep(for: .seconds(20))) != nil, part == .earth || part == .hello,
                play.trick == nil
            else { return }
            play.start(.doze)
        }
    }

    // MARK: The painting

    private var isHome: Bool { [.landing, .yours, .hello].contains(part) }

    private func scene(at now: Date?) -> some View {
        let ship = now.map(flight.ship) ?? self.ship
        return ZStack {
            StoryBackdrop(
                isHome ? .home : .sky, pan: now.map(flight.pan) ?? (part == .light ? 0.04 : isHome ? 0 : -0.04))
            StoryStage {
                if [.flight, .earth, .dive].contains(part) {
                    ZStack {
                        ForEach(StoryFlight.planets.indices, id: \.self) { index in
                            let planet = StoryFlight.planets[index]
                            planet.look.picture.resizable().scaledToFit().frame(width: planet.width)
                                .position(
                                    x: (now == nil ? .over : flight).x(ofPlanet: index, at: now ?? .now), y: planet.y)
                        }
                    }
                    .scaleEffect(worldZoom, anchor: UnitPoint(x: 196.0 / 393, y: 400.0 / 852))
                    .accessibilityHidden(true)
                }
                if isHome { glow }
                touches
                if part != .hello { lightOnStage(at: now.map(flight.light) ?? light) }
                NudgeShip(
                    at: ship, landing: Self.nudge, out: out,
                    rest: part == .light ? .listen : .idle, trick: $play.trick
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                nudgeForVoiceOver(at: NudgeShip.nudge(at: out, from: ship, to: Self.nudge))
                ForEach(play.bubbles) { bubble in StoryBubbleView(bubble: bubble) { play.pop(bubble) } }
                if let saying = play.saying { sayingOnStage(saying) }
                ForEach(bursts) { LightBurst(count: $0.count).position($0.at) }
                bloomOnStage
            }
        }
    }

    private func lightOnStage(at spot: StorySpot) -> some View {
        Button(action: tapLight) { StoryLight(size: spot.size).contentShape(.circle) }
            .buttonStyle(.plain)
            .accessibilityLabel("The light")
            .allowsHitTesting(part == .light || part == .earth)
            .accessibilityHidden(part != .light && part != .earth)
            .position(x: spot.x, y: spot.y)
    }

    /// Only as big as Nudge is: the ship's own view fills the stage, and would cover the light.
    private func nudgeForVoiceOver(at nudge: StorySpot) -> some View {
        Color.clear.frame(width: 168 * nudge.size, height: 228 * nudge.size)
            .accessibilityElement()
            .accessibilityLabel("Nudge")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if canPlay { play.tapNudge(isAboard: out == 0) } }
            .position(x: nudge.x, y: nudge.y - 108 * nudge.size)
            .allowsHitTesting(false)
    }

    private var glow: some View {
        Circle().fill(
            RadialGradient(
                colors: [StoryColor.gold.opacity(0.8), StoryColor.gold.opacity(0)], center: .center, startRadius: 0,
                endRadius: 420)
        )
        .frame(width: 840, height: 840)
        .opacity(part == .hello ? 0 : 0.42)
        .animation(.easeOut(duration: 0.5), value: part)
        .position(x: Self.onGrass.x, y: Self.onGrass.y)
        .allowsHitTesting(false)
    }

    private var bloomOnStage: some View {
        Circle().fill(StoryColor.bloom)
            .frame(width: 200, height: 200)
            .opacity(bloom.opacity)
            .centred(at: bloom.spot)
            .allowsHitTesting(false)
    }

    /// Everywhere else: a few sparks where you tapped, and the story goes on where a tap moves it.
    private var touches: some View {
        Color.clear.contentShape(.rect)
            .gesture(
                SpatialTapGesture().onEnded { tap in
                    if canPlay, isOnNudge(tap.location) {
                        sparkle(9, at: tap.location)
                        play.tapNudge(isAboard: out == 0)
                    } else {
                        sparkle(5, at: tap.location)
                        play.touch()
                        goOn()
                    }
                }
            )
            .accessibilityHidden(true)
    }

    // MARK: Playing with Nudge

    /// While a tap moves the story on, Nudge doesn't take it.
    private var canPlay: Bool { [.light, .earth, .hello].contains(part) }

    private var nudgeNow: StorySpot { NudgeShip.nudge(at: out, from: ship, to: Self.nudge) }

    private func isOnNudge(_ tap: CGPoint) -> Bool {
        let nudge = nudgeNow
        return abs(tap.x - nudge.x) < max(28, 84 * nudge.size)
            && (nudge.y - 222 * nudge.size...nudge.y + 6).contains(tap.y)
    }

    /// Over its head, and never past the sides of the screen.
    private func sayingOnStage(_ saying: StoryPlay.Saying) -> some View {
        let nudge = nudgeNow
        return StorySaying(saying.words, isAlien: saying.isAlien)
            .visualEffect { saying, size in
                let half = size.size.width / 2 + 14
                return saying.offset(x: min(max(nudge.x, half), 393 - half) - nudge.x)
            }
            .position(x: nudge.x, y: nudge.y - 296 * nudge.size)
            .transition(.opacity)
            .allowsHitTesting(false)
    }

    // MARK: The words

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button(action: onSkip) {
                    Text("Skip").storyHint().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
            }
            // In the same place, so the old line never pushes what comes after it.
            ZStack(alignment: .topLeading) {
                Color.clear
                // A long title in large text reaches over the light, which still has to take its tap.
                if !line.isEmpty { Text(line).storyTitle().id(line).transition(.swapped).allowsHitTesting(false) }
                if part == .hello { StoryHello(play: play, onEnd: onEnd).transition(.swapped) }
            }
            .padding(.top, NudgeSpace.m)
            VStack(spacing: NudgeSpace.xs) {
                if part == .light || part == .earth {
                    Text("Tap the light").storyHint().transition(.opacity).allowsHitTesting(false)
                }
                if part == .light {
                    Button(action: onAccount) {
                        Text("I already have an account").storyHint().frame(minHeight: 44).contentShape(.rect)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .animation(.default, value: line)
        .animation(.default, value: part == .hello)
        .onChange(of: line) { if !line.isEmpty { AccessibilityNotification.Announcement(line).post() } }
        // Any larger, the words would hide the painting they're about.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, NudgeSpace.xxl)
        .padding(.vertical, NudgeSpace.s)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.magicTap, goOn)
    }

    // MARK: The story

    private func tapLight() {
        play.touch()
        // Awake for what comes next.
        play.trick = nil
        play.stopTalking()
        if part == .light {
            part = .flight
        } else if part == .earth {
            part = .dive
        }
    }

    private func goOn() {
        switch part {
        case .flight: flight.hurry(at: .now)
        case .yours: part = .hello
        default: break
        }
    }

    private func sparkle(_ count: Int, at spot: CGPoint) {
        let burst = Burst(at: spot, count: count)
        bursts.append(burst)
        Task {
            try? await Task.sleep(for: .seconds(1))
            bursts.removeAll { $0.id == burst.id }
        }
    }

    /// Plays the part it's in, up to the next one. Leaving the screen stops it.
    private func goOnWithPart() async {
        do {
            switch part {
            case .light: line = "Nudge heard something, very far away."
            case .flight: try await fly()
            case .earth: break
            case .dive: try await dive()
            case .landing: try await land()
            case .yours:
                line = "It's coming from you."
                try await Task.sleep(for: .seconds(2.6))
                part = .hello
            case .hello:
                line = ""
                withAnimation(reduceMotion ? nil : .linear(duration: NudgeShip.hopTime)) { out = 1 }
                if !reduceMotion { try await Task.sleep(for: .seconds(NudgeShip.hopTime)) }
                play.touch()
            }
        } catch {}  // Only a cancelled wait: the next part, or leaving, has taken over.
    }

    private func fly() async throws {
        flight = StoryFlight(start: .now, isStill: reduceMotion)
        while !flight.isOver(at: .now) {
            line = flight.line(at: .now)
            try await Task.sleep(for: .milliseconds(30))
        }
        line = flight.line(at: .now)
        ship = flight.ship(at: .now)
        light = Self.atEarth
        if !reduceMotion { try await Task.sleep(for: .milliseconds(250)) }
        part = .earth
    }

    private func dive() async throws {
        line = ""
        sparkle(14, at: CGPoint(x: Self.atEarth.x, y: Self.atEarth.y))
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { light.size = 1.9 }
            withAnimation(.timingCurve(0.6, 0, 0.85, 0.5, duration: 1.4)) { worldZoom = 3.4 }
            withAnimation(.timingCurve(0.5, 0, 0.75, 0.45, duration: 1.05)) { ship = StorySpot(196, 406, size: 0.03) }
            withAnimation(.timingCurve(0.6, 0, 0.8, 0.4, duration: 0.95).delay(0.45)) { bloom.spot.size = 13 }
            withAnimation(.easeOut(duration: 0.3).delay(0.45)) { bloom.opacity = 1 }
            try await Task.sleep(for: .milliseconds(1450))
        } else {
            try await stillBeat()
        }
        light = Self.onGrass
        ship = StorySpot(290, reduceMotion ? 700 : -30, size: 0.4)
        part = .landing
    }

    private func land() async throws {
        if !reduceMotion {
            try await Task.sleep(for: .milliseconds(120))
            withAnimation(.timingCurve(0.3, 0.1, 0.2, 1, duration: 1.5)) {
                bloom.spot = StorySpot(Self.onGrass.x, Self.onGrass.y, size: 0.3)
            }
            withAnimation(.easeOut(duration: 1.3).delay(0.1)) { bloom.opacity = 0 }
            try await Task.sleep(for: .milliseconds(150))
            withAnimation(.timingCurve(0.2, 0.65, 0.25, 1, duration: 2.3)) { ship.y = 700 }
            try await Task.sleep(for: .milliseconds(2200))
        } else {
            try await stillBeat()
        }
        part = .yours
    }

    /// With Reduce Motion nothing moves, but each part still gets its moment: SwiftUI drops a `task(id:)` that changes
    /// again and again in one frame, and the story stopped at the landing.
    private func stillBeat() async throws { try await Task.sleep(for: .milliseconds(400)) }
}

#if DEBUG
    /// -story (Xcode builds only): the setup's story, as far as it's built. It starts over at the end.
    struct StorySample: View {
        @State private var round = 0

        var body: some View {
            StoryArrival(onAccount: {}, onSkip: startOver, onEnd: startOver).id(round)
        }

        private func startOver() { round += 1 }
    }
#endif

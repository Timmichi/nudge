import NudgeUI
import SwiftUI

/// The setup's opening (specs/019-first-setup): Nudge among the lights, the flight after a new one, and the landing where
/// it turns out to be yours. The setup carries on when `onEnd` is called.
struct StoryArrival: View {
    /// Nil in practice.
    let onAccount: (() -> Void)?
    let onSkip: () -> Void
    /// Nudge has hopped out of the UFO, which is in the scene behind.
    @Binding var isOut: Bool
    /// What Nudge does once, in the scene behind.
    @Binding var trick: NudgeFilm.Move?
    let onEnd: () -> Void
    @State private var isLanded = false
    @State private var isOpen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // A tap meant for the flight must not press its button.
            if isLanded { StoryMeeting(trick: $trick, onEnd: onEnd).allowsHitTesting(isOut) }
            if isOpen {
                StoryOpening(onAccount: onAccount, onSkip: onSkip, isLanded: $isLanded) {
                    isOpen = false
                    withAnimation(reduceMotion ? nil : .linear(duration: NudgeShip.hopTime)) { isOut = true }
                }
            }
        }
        // Back here from the next screen, it starts over.
        .onAppear { isOut = false }
    }
}

/// The UFO has landed and Nudge hops out.
private struct StoryMeeting: View {
    @Binding var trick: NudgeFilm.Move?
    let onEnd: () -> Void
    @State private var taps = 0
    @AccessibilityFocusState private var onTitle: Bool

    private static let tricks: [NudgeFilm.Move] = [.joy, .spark, .dance]

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            Text("The light is coming from you.").storyTitle().accessibilityFocused($onTitle)
            Spacer()
            NudgeButton("Hi, Nudge", action: onEnd)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 72).padding(.bottom, NudgeSpace.s).padding(.horizontal, NudgeSpace.xxl)
        // Any larger, the words cover the light.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // A tap anywhere but the button is for Nudge, who does its next trick.
        .background {
            Color.clear.contentShape(.rect)
                .onTapGesture {
                    guard trick == nil else { return }
                    trick = Self.tricks[taps % Self.tricks.count]
                    taps += 1
                }
                .accessibilityHidden(true)
        }
        .sensoryFeedback(.impact, trigger: taps)
        .task { onTitle = true }
    }
}

/// Space at night. You tap the new light and Nudge flies after it, past two planets, to Earth.
private struct StoryOpening: View {
    let onAccount: (() -> Void)?
    let onSkip: () -> Void
    @Binding var isLanded: Bool
    let onGone: () -> Void
    @State private var flight = StoryFlight(start: .distantFuture)
    /// You've tapped the new light.
    @State private var hasLeft = false
    @State private var line = Self.first
    @State private var night = 1.0
    @State private var pulse = false
    /// Nudge dances when you tap it. Aboard it only dances: a hop would poke through the glass.
    @State private var trick: NudgeFilm.Move?
    @State private var nudgeTaps = 0
    /// Sparks where you tapped the sky.
    @State private var bursts: [Burst] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Burst: Identifiable {
        let id = UUID()
        let at: CGPoint
    }

    private static let first = "Out here, every friendship is a light."
    /// Friendships far away: two lights each, with a line between them.
    private static let friends = [
        (StorySpot(52, 392, size: 0.22), StorySpot(116, 446, size: 0.17)),
        (StorySpot(286, 470, size: 0.17), StorySpot(344, 536, size: 0.22)),
    ]

    var body: some View {
        TimelineView(.animation(paused: !hasLeft || isLanded)) { time in
            let pan = flight.pan(at: time.date)
            ZStack {
                LinearGradient(
                    colors: [StoryColor.yoursInk, StoryColor.yours.mix(with: StoryColor.yoursInk, by: 0.55)],
                    startPoint: .top, endPoint: .bottom)
                StoryBackdrop(.sky, pan: pan, isShaded: false).opacity(0.55)
                StorySkyLife(stars: 1, motes: 0)
                StoryStage { stage(at: time.date) }
            }
        }
        .ignoresSafeArea()
        .overlay { words }
        .opacity(night)
        .allowsHitTesting(!isLanded)
        .accessibilityHidden(isLanded)
        .sensoryFeedback(.impact, trigger: hasLeft)
        .sensoryFeedback(.impact(weight: .light), trigger: bursts.last?.id)
        .sensoryFeedback(.impact, trigger: nudgeTaps)
        .task(id: hasLeft) { if hasLeft { await fly() } }
        .onAppear { pulse = true }
    }

    @ViewBuilder private func stage(at now: Date) -> some View {
        let ship = flight.ship(at: now)
        let light = flight.light(at: now)
        // Under everything: a tap on Nudge makes it dance, and anywhere else leaves sparks and hurries the flight.
        Color.clear.contentShape(.rect)
            .gesture(
                SpatialTapGesture().onEnded { tap in
                    let nudge = NudgeShip.nudge(at: 0, from: ship, to: ship)
                    if abs(tap.location.x - nudge.x) < max(28, 84 * nudge.size),
                        (nudge.y - 222 * nudge.size...nudge.y + 6).contains(tap.location.y)
                    {
                        nudgeTaps += 1
                        if trick == nil { trick = .dance }
                    } else {
                        sparkle(at: tap.location)
                        if hasLeft { flight.hurry(at: .now) }
                    }
                }
            )
            .accessibilityHidden(true)
        Group {
            Path { path in
                for (one, other) in Self.friends {
                    path.move(to: CGPoint(x: one.x, y: one.y))
                    path.addLine(to: CGPoint(x: other.x, y: other.y))
                }
            }
            .stroke(StoryColor.gold.opacity(0.4), lineWidth: 1.5)
            ForEach(Self.friends.flatMap { [$0.0, $0.1] }, id: \.x) { spot in
                StoryLight(size: spot.size).position(x: spot.x, y: spot.y)
            }
        }
        .opacity(hasLeft ? 0 : 0.7)
        .animation(.easeOut(duration: 0.6), value: hasLeft)
        .allowsHitTesting(false)
        if hasLeft {
            ForEach(StoryFlight.planets.indices, id: \.self) { index in
                let planet = StoryFlight.planets[index]
                planet.look.picture.resizable().scaledToFit().frame(width: planet.width)
                    .position(x: flight.x(ofPlanet: index, at: now), y: planet.y)
            }
        } else {
            // A ring that spreads from the new light, so it's the one to tap.
            Circle().stroke(StoryColor.gold, lineWidth: 2).frame(width: 96, height: 96)
                .scaleEffect(pulse && !reduceMotion ? 1.7 : 1).opacity(pulse && !reduceMotion ? 0 : 0.9)
                .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                .position(x: light.x, y: light.y)
                .allowsHitTesting(false)
        }
        Button {
            flight = StoryFlight(start: .now, isStill: reduceMotion)
            hasLeft = true
        } label: {
            StoryLight(size: light.size).frame(width: 140, height: 140).contentShape(.circle)
        }
        .buttonStyle(.plain).disabled(hasLeft)
        .accessibilityLabel("The new light")
        .accessibilityHidden(hasLeft)
        .position(x: light.x, y: light.y)
        NudgeShip(at: ship, landing: ship, out: 0, rest: .idle, trick: $trick)
            .allowsHitTesting(false)
        ForEach(bursts) { LightBurst(count: 5).position($0.at).allowsHitTesting(false) }
    }

    private var words: some View {
        VStack(spacing: NudgeSpace.xs) {
            ZStack(alignment: .top) {
                if !line.isEmpty {
                    Text(line).storyTitle().multilineTextAlignment(.center).id(line).transition(.swapped)
                }
            }
            .frame(maxWidth: .infinity).padding(.top, 64)
            if !hasLeft { Text("Nudge keeps them lit.").storyLine().multilineTextAlignment(.center) }
            Spacer()
            if !hasLeft {
                Text("Tap the new light").storyHint().accessibilityHidden(true).padding(.bottom, NudgeSpace.m)
                if let onAccount {
                    Button(action: onAccount) {
                        Text("I already have an account").storyHint().multilineTextAlignment(.center)
                            .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, NudgeSpace.xxl).padding(.bottom, NudgeSpace.s)
        .overlay(alignment: .topTrailing) {
            Button(action: onSkip) {
                Text("Skip").storyHint().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, NudgeSpace.xxl).padding(.top, NudgeSpace.s)
        }
        .animation(.default, value: hasLeft)
        // Any larger, the words cover the lights.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func fly() async {
        say("")
        while !flight.isOver(at: .now) {
            guard await wait(0.1) else { return }
            let next = flight.line(at: .now)
            if next != line { say(next) }
        }
        guard await wait(reduceMotion ? 1.4 : 0.9) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { isLanded = true }
        let gone = reduceMotion ? 0.3 : 1.4
        withAnimation(.easeInOut(duration: gone)) { night = 0 }
        guard await wait(gone) else { return }
        onGone()
    }

    private func sparkle(at spot: CGPoint) {
        let burst = Burst(at: spot)
        bursts.append(burst)
        Task {
            try? await Task.sleep(for: .seconds(1))
            bursts.removeAll { $0.id == burst.id }
        }
    }

    private func say(_ next: String) {
        withAnimation { line = next }
        if !next.isEmpty { AccessibilityNotification.Announcement(next).post() }
    }

    /// False once the screen has gone.
    private func wait(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

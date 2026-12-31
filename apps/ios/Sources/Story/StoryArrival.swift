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
    let onEnd: () -> Void
    @State private var isLanded = false
    @State private var isOpen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // A tap meant for the flight must not press its button.
            if isLanded { StoryMeeting(onEnd: onEnd).allowsHitTesting(isOut) }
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
    let onEnd: () -> Void
    @AccessibilityFocusState private var onTitle: Bool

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let first = "Out here, every friendship is a light."
    /// Friendships far away: two lights each, with a line between them.
    private static let friends = [
        (StorySpot(64, 348, size: 0.42), StorySpot(142, 404, size: 0.3)),
        (StorySpot(58, 520, size: 0.36), StorySpot(170, 556, size: 0.28)),
        (StorySpot(226, 452, size: 0.3), StorySpot(334, 548, size: 0.38)),
    ]

    var body: some View {
        TimelineView(.animation(paused: !hasLeft || isLanded)) { time in
            let pan = flight.pan(at: time.date)
            ZStack {
                LinearGradient(
                    colors: [StoryColor.yoursInk, StoryColor.yours.mix(with: StoryColor.yoursInk, by: 0.55)],
                    startPoint: .top, endPoint: .bottom)
                StoryBackdrop(.sky, isShaded: false).opacity(0.55)
                    .visualEffect { sky, room in sky.offset(x: pan * room.size.width) }
                StorySkyLife(stars: 1, motes: 0)
                StoryStage { stage(at: time.date) }
            }
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture { if hasLeft { flight.hurry(at: .now) } }
        .overlay { words }
        .opacity(night)
        .allowsHitTesting(!isLanded)
        .accessibilityHidden(isLanded)
        .sensoryFeedback(.impact, trigger: hasLeft)
        .task(id: hasLeft) { if hasLeft { await fly() } }
        .onAppear { pulse = true }
    }

    @ViewBuilder private func stage(at now: Date) -> some View {
        let ship = flight.ship(at: now)
        let light = flight.light(at: now)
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
        .opacity(hasLeft ? 0 : 1)
        .animation(.easeOut(duration: 0.6), value: hasLeft)
        if hasLeft {
            ForEach(StoryFlight.planets.indices, id: \.self) { index in
                let planet = StoryFlight.planets[index]
                planet.look.picture.resizable().scaledToFit().frame(width: planet.width)
                    .position(x: flight.x(ofPlanet: index, at: now), y: planet.y)
            }
        } else {
            // A ring that spreads from the new light, so it's the one to tap.
            Circle().stroke(StoryColor.gold.opacity(0.7), lineWidth: 1.5).frame(width: 84, height: 84)
                .scaleEffect(pulse && !reduceMotion ? 1.35 : 1).opacity(pulse && !reduceMotion ? 0 : 1)
                .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                .position(x: light.x, y: light.y)
        }
        Button {
            flight = StoryFlight(start: .now, isStill: reduceMotion)
            hasLeft = true
        } label: {
            StoryLight(size: light.size).frame(width: 120, height: 120).contentShape(.circle)
        }
        .buttonStyle(.plain).disabled(hasLeft)
        .accessibilityLabel("The new light")
        .accessibilityHidden(hasLeft)
        .position(x: light.x, y: light.y)
        NudgeShip(at: ship, landing: ship, out: 0, rest: .idle)
            .allowsHitTesting(false)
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

    private func say(_ next: String) {
        withAnimation { line = next }
        if !next.isEmpty { AccessibilityNotification.Announcement(next).post() }
    }

    /// False once the screen has gone.
    private func wait(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

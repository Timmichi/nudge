import NudgeUI
import SwiftUI

/// Playing with Nudge in the setup (specs/019-first-setup): each tap brings its next move, and there are bubbles to pop.
@MainActor @Observable
final class StoryPlay {
    var trick: NudgeFilm.Move? {
        didSet { if trick == nil { startedAt = nil } }
    }
    private(set) var saying: Saying?
    private(set) var bubbles: [StoryBubble] = []
    /// You've said hi. Until then Nudge talks in its own letters.
    var hasMet = false
    /// You've tapped Nudge at least once, so it needs no hint.
    private(set) var hasPlayed = false
    /// Goes up with every touch: the phone taps back, and Nudge stays awake.
    private(set) var touches = 0

    struct Saying: Equatable {
        let words: String
        let isAlien: Bool
    }

    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var hasSaid: Set<NudgeFilm.Move> = []
    @ObservationIgnored private var hush: Task<Void, Never>?

    private static let tricks: [(move: NudgeFilm.Move, words: String)] = [
        (.joy, "That tickles!"), (.spark, "Did you see that?"), (.dance, "This is my best move."),
    ]

    func touch() { touches += 1 }

    /// A tap on Nudge. Aboard it only dances: a hop would poke through the glass.
    func tapNudge(isAboard: Bool, at now: Date = .now) {
        touch()
        hasPlayed = true
        if trick == .doze {
            start(isAboard ? .dance : .joy, at: now)
            say("I was listening!")
        } else if let startedAt, now.timeIntervalSince(startedAt) < 1.2 {
            return
        } else {
            let trick = Self.tricks[isAboard ? 2 : next % Self.tricks.count]
            if !isAboard { next += 1 }
            start(trick.move, at: now)
            if hasSaid.insert(trick.move).inserted { say(trick.words) }
        }
    }

    func start(_ move: NudgeFilm.Move, at now: Date = .now) {
        trick = move
        startedAt = now
    }

    func say(_ words: String) {
        saying = Saying(words: words, isAlien: !hasMet)
        hush?.cancel()
        hush = Task {
            guard (try? await Task.sleep(for: .seconds(2.4))) != nil else { return }
            saying = nil
        }
    }

    func stopTalking() {
        hush?.cancel()
        saying = nil
    }

    func blow(_ bubble: StoryBubble) { bubbles.append(bubble) }

    /// Your tap on a bubble: Nudge likes it, without a word.
    func pop(_ bubble: StoryBubble) {
        touch()
        burst(bubble.id)
        start(bubble.way == .carried ? .joy : .spark)
    }

    func popCarried() {
        for bubble in bubbles where bubble.way == .carried { burst(bubble.id) }
    }

    private func burst(_ id: StoryBubble.ID) {
        guard let index = bubbles.firstIndex(where: { $0.id == id }), !bubbles[index].isPopped else { return }
        bubbles[index].isPopped = true
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            bubbles.removeAll { $0.id == id }
        }
    }
}

/// A bubble Nudge plays with: `carried` floats in and bounces on its head, `drifting` hangs around it.
struct StoryBubble: Identifiable, Equatable {
    enum Way { case carried, drifting }

    let id = UUID()
    let way: Way
    let spot: StorySpot
    /// How wide it is.
    let size: CGFloat
    var isPopped = false

    static var carried: StoryBubble { .init(way: .carried, spot: StorySpot(196, 446), size: 92) }
    static var drifting: [StoryBubble] {
        [(70, 560, 58), (322, 520, 74), (46, 420, 40), (288, 400, 46), (338, 640, 38)].map { x, y, size in
            StoryBubble(way: .drifting, spot: StorySpot(x, y), size: size)
        }
    }
}

/// The bubble on the stage. With Reduce Motion it hangs still.
struct StoryBubbleView: View {
    let bubble: StoryBubble
    let onPop: () -> Void
    @State private var isHere = false
    @State private var bounces = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Bounce {
        var y: CGFloat = 0, wide: CGFloat = 1, tall: CGFloat = 1
    }

    var body: some View {
        let way = bubble.way
        Button(action: onPop) {
            SoapBubble(size: bubble.size, isPopped: bubble.isPopped).padding(6).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(bubble.isPopped)
        .accessibilityLabel("Pop the bubble")
        .keyframeAnimator(initialValue: Bounce(), repeating: bounces) { bubble, now in
            bubble.scaleEffect(x: now.wide, y: now.tall, anchor: .bottom).offset(y: now.y)
        } keyframes: { _ in
            let curve = UnitCurve.bezier(
                startControlPoint: UnitPoint(x: 0.3, y: 0), endControlPoint: UnitPoint(x: 0.6, y: 1))
            KeyframeTrack(\.wide) {
                LinearKeyframe(1.07, duration: 0.15, timingCurve: curve)
                LinearKeyframe(1, duration: 0.15, timingCurve: curve)
                LinearKeyframe(1, duration: 0.95)
            }
            KeyframeTrack(\.tall) {
                LinearKeyframe(0.92, duration: 0.15, timingCurve: curve)
                LinearKeyframe(1, duration: 0.15, timingCurve: curve)
                LinearKeyframe(1, duration: 0.95)
            }
            KeyframeTrack(\.y) {
                LinearKeyframe(0, duration: 0.3)
                LinearKeyframe(-44, duration: 0.475, timingCurve: curve)
                LinearKeyframe(0, duration: 0.475, timingCurve: curve)
            }
        }
        .phaseAnimator(way == .drifting && !reduceMotion ? [false, true] : [false]) { bubble, isUp in
            bubble.offset(x: isUp ? 8 : 0, y: isUp ? -16 : 0)
        } animation: { _ in
            .easeInOut(duration: 2.1)
        }
        .scaleEffect(way == .drifting && !isHere ? 0.2 : 1)
        .opacity(isHere ? 1 : 0)
        .keyframeAnimator(initialValue: CGSize.zero, trigger: isHere) { bubble, off in
            bubble.offset(off)
        } keyframes: { _ in
            KeyframeTrack(\.width) {
                MoveKeyframe(way == .carried && !reduceMotion ? -270 : 0)
                CubicKeyframe(way == .carried && !reduceMotion ? -130 : 0, duration: 1.1)
                CubicKeyframe(way == .carried && !reduceMotion ? -22 : 0, duration: 1)
                CubicKeyframe(0, duration: 0.5)
            }
            KeyframeTrack(\.height) {
                MoveKeyframe(reduceMotion ? 0 : way == .carried ? -20 : 120)
                CubicKeyframe(way == .carried && !reduceMotion ? -74 : 0, duration: way == .carried ? 1.1 : 0.9)
                CubicKeyframe(way == .carried && !reduceMotion ? -56 : 0, duration: 1)
                CubicKeyframe(0, duration: 0.5)
            }
        }
        .position(x: bubble.spot.x, y: bubble.spot.y)
        .task {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { isHere = true }
            guard way == .carried, !reduceMotion, (try? await Task.sleep(for: .seconds(2.6))) != nil else { return }
            bounces = true
        }
    }
}

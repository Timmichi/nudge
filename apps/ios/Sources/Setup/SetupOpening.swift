import NudgeUI
import SwiftUI

/// Meeting Nudge and why it's here (specs/019-first-setup, steps 1 and 2): one picture that moves from screen to screen,
/// with the alien in it all the way.
struct SetupOpening: View {
    enum Beat: Int, CaseIterable {
        case hello, remembers, yourself

        var title: String {
            switch self {
            case .hello: "Hi, I’m Nudge"
            case .remembers: "I remember\nwhat’s new"
            case .yourself: "Can’t I text\nthem myself?"
            }
        }

        var line: String {
            switch self {
            case .hello: "I tell you when to say hi to a friend. A\u{a0}quick text counts."
            case .remembers: "Tell me Priya has a new job and I’ll remind you to ask about it. Tap the bubble."
            case .yourself: "Yes, please do. I’m for the weeks you forget, or don’t know what to say."
            }
        }

        /// The main button's words; nil where you tap a bubble.
        var button: String? {
            switch self {
            case .hello: "Hi, Nudge"
            case .remembers: nil
            case .yourself: "Pick a friend"
            }
        }

        var next: Beat? { Beat(rawValue: rawValue + 1) }
    }

    let onAccount: (() -> Void)?
    let onDone: () -> Void
    @State private var beat: Beat
    /// The bubble was popped: it bursts and taps the phone.
    @State private var popped = false
    /// The alien is up in the air, just after the bubble burst over it.
    @State private var hopping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(from beat: Beat = .hello, onAccount: (() -> Void)?, onDone: @escaping () -> Void) {
        _beat = State(initialValue: beat)
        self.onAccount = onAccount
        self.onDone = onDone
    }

    var body: some View {
        SetupPage(title: beat.title, line: beat.line, main: main, quiet: quiet) {
            GeometryReader { stage in
                // On a short phone the whole picture shrinks, so nothing in it overlaps.
                let fit = min(1, stage.size.height / Self.roomNeeded)
                picture(CGSize(width: stage.size.width / fit, height: stage.size.height / fit))
                    .frame(width: stage.size.width / fit, height: stage.size.height / fit)
                    .scaleEffect(fit, anchor: .topLeading)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: popped)
        .task(id: popped) { if popped, !reduceMotion { await hop() } }
    }

    private var main: SetupChoice? {
        beat.button.map { SetupChoice(title: $0) { carryOn() } }
    }

    private var quiet: SetupChoice? {
        guard beat == .hello else { return nil }
        return onAccount.map { SetupChoice(title: "I already have an account", action: $0) }
    }

    private func carryOn() {
        guard let next = beat.next else { return onDone() }
        withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 0.6)) { beat = next }
    }

    private func pop() {
        // A second tap on the bubble as it bursts would skip the next screen.
        guard beat == .remembers else { return }
        popped = true
        carryOn()
    }

    private func hop() async {
        withAnimation(.easeOut(duration: 0.18)) { hopping = true }
        // Leaving the screen ends the wait early, and it still lands.
        try? await Task.sleep(for: .seconds(0.18))
        withAnimation(.bouncy(duration: 0.4)) { hopping = false }
    }

    // MARK: The picture

    /// The height the picture is drawn for.
    private static let roomNeeded = 440.0
    /// The middle of the bubble you tap.
    private static let bubble = UnitPoint(x: 0.5, y: 0.28)

    private func picture(_ stage: CGSize) -> some View {
        let at = { (spot: UnitPoint) in CGPoint(x: spot.x * stage.width, y: spot.y * stage.height) }
        return ZStack {
            alien.position(at(UnitPoint(x: 0.5, y: beat == .remembers ? 0.76 : 0.48))).allowsHitTesting(false)
            if beat == .remembers {
                Button(action: pop) { BubbleView(Self.sample).contentShape(.circle).background { TapRing() } }
                    .buttonStyle(.plain).modifier(Floating()).transition(.popped).position(at(Self.bubble))
            }
            if popped, !reduceMotion {
                ParticleBurst(origin: at(Self.bubble), big: false).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        // The phone's text size changes the words above; the picture keeps its shape.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var alien: some View {
        Image.nudgeStanding.resizable().scaledToFit().frame(height: beat == .remembers ? 150 : 200)
            .modifier(Floating())
            .offset(y: hopping ? -34 : 0)
            .accessibilityHidden(true)
    }

    private static let sample: Bubble = {
        var bubble = Bubble(
            id: "setup", kind: .justInTime, eyebrow: "", title: "Ask how week one went",
            subline: "Priya started a new job", stars: 0,
            person: .init(name: "Priya", photo: SampleFace.named("priya")))
        bubble.nudgeSays = true
        return bubble
    }()
}

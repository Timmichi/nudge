import NudgeUI
import QuartzCore
import SwiftUI

/// Today's bubbles on the board, each where `BubblePhysics` has it this frame: drifting to its spot, bobbing there,
/// nudging its neighbours out of the way, and moving to the nearest open spot when another leaves (spec F3). Holding
/// one still for 0.2 s lifts it, to drag onto an action (spec F6). With Reduce Motion on they sit still on their spots.
struct FloatingBubbles: View {
    /// The bubbles in view, most important first, one per spot.
    let bubbles: [Bubble]
    /// Each spot's centre on the board, most prominent first.
    let spots: [CGPoint]
    /// The board's size in its own points, and how much it's scaled to fit the screen.
    let board: CGSize
    let scale: CGFloat
    var onOpen: ((String) -> Void)?
    /// Dropping a bubble on an action, by its id; nil when there's nothing to do (the sample), and then nothing lifts.
    var onDrop: ((String, HoldAction) -> Void)?

    @State private var motion = BubbleMotion()
    @State private var hold = Hold()
    /// True while a hold is in progress. It resets on its own if iOS cancels the gesture, which is how a cancelled
    /// hold is cleaned up instead of leaving the bubble stuck in the air.
    @GestureState private var holding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The bubble being held and what it's over.
    private struct Hold {
        var id: String?
        var over: HoldAction?
        var arming = HoldArming()
        /// From the finger to the bubble's centre where it was picked up, in screen points.
        var grab: CGSize?
        /// When the last hold ended: the tap that ends a hold isn't also a tap on the bubble.
        var ended = Date.distantPast
    }

    private static let space = "bubbles"

    var body: some View {
        let held = bubbles.first { $0.id == hold.id }
        ZStack(alignment: .topLeading) {
            if let held { HoldFriend(bubble: held, board: board, scale: scale) }
            ForEach(bubbles) { bubble in
                let node = motion.physics.body(bubble.id)
                let position = node?.position ?? .zero
                let isHeld = bubble.id == hold.id
                let lift =
                    isHeld ? NudgeMotion.Hold.liftScale * (hold.over == nil ? 1 : NudgeMotion.Hold.overAction) : 1
                BubbleView(bubble)
                    // Its laid-out width, before the board's scale: what it pushes the others away with.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        motion.setRadius($0 / 2, for: bubble.id)
                    }
                    .contentShape(Circle())
                    .gesture(holdGesture(bubble), including: onDrop == nil ? .none : .all)
                    .simultaneousGesture(TapGesture().onEnded { open(bubble) }, including: onOpen == nil ? .none : .all)
                    .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
                    .accessibilityActions {
                        // The drag's actions, for VoiceOver.
                        if let onDrop {
                            ForEach(HoldAction.actions(for: bubble.kind), id: \.self) { action in
                                Button(action.title) { onDrop(bubble.id, action) }
                            }
                        }
                    }
                    .scaleEffect(scale * (node?.scale ?? 1) * lift)
                    .opacity((node?.opacity ?? 0) * (hold.id == nil || isHeld ? 1 : NudgeMotion.Hold.stagedOpacity))
                    .position(x: position.x * scale, y: position.y * scale)
                    .zIndex(isHeld ? 1 : 0)
            }
            if let held {
                HoldStage(
                    bubble: held, actions: HoldAction.actions(for: held.kind), over: hold.over, board: board,
                    scale: scale
                )
                .zIndex(2)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: bubbles.map(\.id), initial: true) { _, ids in
            // A new bubble counts as coming in from off the right edge, at half height.
            motion.arrange(ids, on: spots, entry: CGPoint(x: board.width * 1.2, y: board.height / 2))
            // The held one left (saved elsewhere, or the board read again): nothing is held any more.
            if let id = hold.id, !ids.contains(id) { hold = Hold(ended: .now) }
        }
        .onChange(of: reduceMotion, initial: true) { _, on in motion.setStill(on) }
        .onChange(of: holding) { _, now in
            // iOS cancelled the hold (a call came in, the app went to the back): let go of it, doing nothing.
            if !now, let id = hold.id { letGo(id, dropping: false) }
        }
        .onAppear { motion.start() }
        .onDisappear { motion.stop() }
    }

    // MARK: Hold and drop (spec F6)

    /// Hold still for 0.2 s and the bubble lifts, with a haptic, before the finger moves. Moving sooner or letting go
    /// sooner is a tap (or nothing).
    private func holdGesture(_ bubble: Bubble) -> some Gesture {
        LongPressGesture(minimumDuration: Self.seconds(NudgeMotion.holdToLift), maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space)))
            .updating($holding) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if hold.id != bubble.id { lift(bubble) }
                if let drag { move(bubble, to: drag.location) }
            }
            .onEnded { value in
                guard case .second(true, _) = value else { return }
                letGo(bubble.id, dropping: true)
            }
    }

    private func open(_ bubble: Bubble) {
        guard hold.id == nil, Date.now.timeIntervalSince(hold.ended) > 0.3 else { return }
        onOpen?(bubble.id)
    }

    private func lift(_ bubble: Bubble) {
        HoldHaptics.lift()
        withAnimation(NudgeMotion.Hold.returnSpring) {
            hold = Hold(id: bubble.id)
            motion.hold(bubble.id)
        }
    }

    private func move(_ bubble: Bubble, to finger: CGPoint) {
        let grab =
            hold.grab
            ?? motion.physics.body(bubble.id).map {
                CGSize(width: $0.position.x * scale - finger.x, height: $0.position.y * scale - finger.y)
            } ?? .zero
        hold.grab = grab
        // Over an action the bubble eases onto the finger, so the action it's on is clear.
        let pull = hold.over == nil ? 1 : NudgeMotion.Hold.pullOverAction
        let point = CGPoint(x: finger.x + grab.width * pull, y: finger.y + grab.height * pull)
        let under = HoldAction.over(
            CGPoint(x: finger.x / scale, y: finger.y / scale), among: HoldAction.actions(for: bubble.kind), on: board)
        let (live, startWait) = hold.arming.move(over: under)
        if startWait, let under { wait(on: under, holding: bubble.id) }
        motion.move(to: CGPoint(x: point.x / scale, y: point.y / scale), overAction: live != nil)
        if live != hold.over { show(over: live) }
    }

    /// Lifted already on an action: once it has stayed there 0.3 s, silently, the action is live.
    private func wait(on action: HoldAction, holding id: String) {
        Task {
            try? await Task.sleep(for: NudgeMotion.armAction)
            guard hold.id == id, hold.arming.waited(on: action) else { return }
            motion.move(to: motion.physics.heldPoint ?? .zero, overAction: true)
            show(over: action)
        }
    }

    private func show(over action: HoldAction?) {
        if action == nil { HoldHaptics.off() } else { HoldHaptics.over() }
        withAnimation(NudgeMotion.Hold.hoverSpring) { hold.over = action }
    }

    /// Let go: on a live action that action happens; anywhere else the bubble springs back to its spot.
    private func letGo(_ id: String, dropping: Bool) {
        guard hold.id == id else { return }
        let action = dropping ? hold.over : nil
        withAnimation(NudgeMotion.Hold.returnSpring) {
            hold = Hold(ended: .now)
            motion.hold(nil)
        }
        if let action {
            HoldHaptics.dropped(on: action)
            onDrop?(id, action)
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

/// Runs `BubblePhysics` once a frame while Today shows: at up to 120 fps while bubbles move, 30 fps while they only
/// float, and not at all while nothing moves (Reduce Motion).
@MainActor @Observable final class BubbleMotion: NSObject {
    private(set) var physics = BubblePhysics()
    @ObservationIgnored private var link: CADisplayLink?

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The display link holds on to this object until it's invalidated, so leaving Today must stop it.
    func stop() {
        link?.invalidate()
        link = nil
    }

    func arrange(_ ids: [String], on spots: [CGPoint], entry: CGPoint) {
        physics.arrange(ids, on: spots, entry: entry)
        wake()
    }

    /// Picks a bubble up, or with nil lets go of it.
    func hold(_ id: String?) {
        physics.hold(id)
        wake()
    }

    /// The finger has the held bubble at `point`, in the board's points; over an action it shrinks behind the pill.
    func move(to point: CGPoint, overAction: Bool) {
        physics.heldPoint = point
        physics.overAction = overAction
        wake()
    }

    func setRadius(_ radius: CGFloat, for id: String) {
        physics.setRadius(radius, for: id)
        wake()
    }

    func setStill(_ still: Bool) {
        physics.still = still
        wake()
    }

    private func wake() { link?.isPaused = false }

    @objc private func tick(_ link: CADisplayLink) {
        // One frame's time, never more than a 30 fps frame, so a slow frame doesn't make a jump.
        let pace = physics.step(min(link.targetTimestamp - link.timestamp, 1.0 / 30))
        let range =
            switch pace {
            case .full: CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            case .float, .none: CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
            }
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
        link.isPaused = pace == .none
    }
}

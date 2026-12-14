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
    /// The space the board is drawn in, on screen: the board sits across its middle.
    let area: CGSize
    /// The hold stage on screen (`HoldLayout`): from `stageTop` below the board's top down to the tab bar.
    let stage: CGSize
    /// Each bubble's friend's pips, by bubble id: shown under their name while it's held.
    let pips: [String: Int]
    var onOpen: ((String) -> Void)?
    /// Dropping a bubble on an action, by its id; nil when there's nothing to do, and then nothing lifts.
    var onDrop: ((String, HoldAction) -> Void)?
    /// The done moment to play, and where to play it, in `TodayView.space`: where its bubble was, or for Kept your
    /// word the board's middle.
    var moment: TodayStore.Moment?
    var onMoment: ((TodayStore.Moment, CGPoint) -> Void)?
    /// The live action the held bubble is over, or nil: Today shows its words at the top of the screen.
    var onOver: ((HoldAction?) -> Void)?
    /// A bubble was picked up (true) or let go (false): Today hides the tray and dims the strip while one is held.
    var onHolding: ((Bool) -> Void)?

    @State private var motion = BubbleMotion()
    /// The board's top left in `TodayView.space`.
    @State private var origin = CGPoint.zero
    @State private var hold = Hold()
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
        /// This hold, so a wait begun on an earlier one can't arm it.
        var token = UUID()
    }

    private static let space = "bubbles"

    /// How far in from the left the board starts: it's centred when the space is wider than it (a short phone, or
    /// larger text, scales it to the height).
    private var inset: CGFloat { HoldLayout.boardInset(area: area, board: board, scale: scale) }

    var body: some View {
        let held = bubbles.first { $0.id == hold.id }
        ZStack(alignment: .topLeading) {
            if let held {
                HoldFriend(bubble: held, pips: pips[held.id], stage: stage).offset(y: NudgeMotion.Hold.stageTop)
            }
            ForEach(bubbles) { bubble in
                let node = motion.physics.body(bubble.id)
                let position = node?.position ?? .zero
                let isHeld = bubble.id == hold.id
                let lift =
                    isHeld ? NudgeMotion.Hold.liftScale * (hold.over == nil ? 1 : NudgeMotion.Hold.overAction) : 1
                // Picked up, any bubble becomes the same size on screen, whatever its words (the motion prototype).
                let radius = node?.radius ?? 0
                let size = isHeld && radius > 0 ? NudgeMotion.Hold.heldSize / (2 * radius) : scale * (node?.scale ?? 1)
                BubbleView(bubble)
                    // Its laid-out width, before the board's scale: what it pushes the others away with.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        motion.setRadius($0 / 2, for: bubble.id)
                    }
                    .contentShape(Circle())
                    .modifier(answers(bubble))
                    .scaleEffect(size * lift)
                    .opacity((node?.opacity ?? 0) * (hold.id == nil || isHeld ? 1 : NudgeMotion.Hold.stagedOpacity))
                    .position(x: inset + position.x * scale, y: position.y * scale)
                    .zIndex(isHeld ? 1 : 0)
            }
            if let held {
                HoldStage(actions: HoldAction.actions(for: held.kind), over: hold.over, stage: stage)
                    .offset(y: NudgeMotion.Hold.stageTop).zIndex(2)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGPoint.self) {
            $0.frame(in: .named(TodayView.space)).origin
        } action: {
            origin = $0
        }
        .onChange(of: moment?.id) {
            // A Task, so the bubble's leaving (the same change) is arranged first and its last place is known.
            guard let moment else { return }
            Task { @MainActor in play(moment) }
        }
        .onChange(of: bubbles.map(\.id), initial: true) { _, ids in
            arrange(ids)
            // The held one left (saved elsewhere, or the board read again): nothing is held any more.
            if let id = hold.id, !ids.contains(id) {
                hold = Hold(ended: .now)
                onOver?(nil)
                onHolding?(false)
            }
        }
        // Larger text rescales the board: the floor, 8 pt above the tray on screen, moves with it.
        .onChange(of: scale) { arrange(bubbles.map(\.id)) }
        .onChange(of: reduceMotion, initial: true) { _, on in motion.setStill(on) }
        .onAppear { motion.start() }
        .onDisappear { motion.stop() }
    }

    /// A new bubble counts as coming in from off the right edge, at half height. The board ends at the reminders tray:
    /// every bubble stays 8 pt (on screen) above its bottom.
    private func arrange(_ ids: [String]) {
        motion.arrange(
            ids, on: spots, entry: CGPoint(x: board.width * 1.2, y: board.height / 2),
            floor: board.height - NudgeSpace.s / max(scale, 0.1))
    }

    private func play(_ moment: TodayStore.Moment) {
        let middle = CGPoint(x: board.width / 2, y: board.height * 0.42)
        let at =
            switch moment.kind {
            case .done: motion.physics.position(of: moment.bubbleId) ?? middle
            case .keptYourWord: middle
            }
        onMoment?(moment, CGPoint(x: origin.x + inset + at.x * scale, y: origin.y + at.y * scale))
    }

    // MARK: Hold and drop (spec F6)

    /// Holding it to drag onto an action, tapping it to open it, and both for VoiceOver.
    private func answers(_ bubble: Bubble) -> some ViewModifier {
        Answers(
            hold: Holdable(
                enabled: onDrop != nil, space: Self.space,
                onMove: { finger in
                    // One bubble at a time: a second finger on another bubble lifts nothing.
                    guard hold.id == nil || hold.id == bubble.id else { return }
                    if hold.id != bubble.id { lift(bubble) }
                    if let finger { move(bubble, to: finger) }
                },
                onEnd: { letGo(bubble.id, dropping: true) },
                onCancel: { letGo(bubble.id, dropping: false) }),
            actions: onDrop == nil ? [] : HoldAction.actions(for: bubble.kind),
            opens: onOpen != nil,
            open: { open(bubble) },
            openNow: { onOpen?(bubble.id) },
            drop: { onDrop?(bubble.id, $0) })
    }

    private func open(_ bubble: Bubble) {
        guard hold.id == nil, Date.now.timeIntervalSince(hold.ended) > 0.3 else { return }
        onOpen?(bubble.id)
    }

    private func lift(_ bubble: Bubble) {
        HoldHaptics.lift()
        onHolding?(true)
        withAnimation(NudgeMotion.Hold.returnSpring) {
            hold = Hold(id: bubble.id)
            // Drawn `heldSize` across on screen, so it pushes the others that far in the board's points.
            motion.hold(bubble.id, radius: NudgeMotion.Hold.heldSize / 2 / scale)
        }
    }

    private func move(_ bubble: Bubble, to finger: CGPoint) {
        let grab =
            hold.grab
            ?? motion.physics.body(bubble.id).map {
                CGSize(width: inset + $0.position.x * scale - finger.x, height: $0.position.y * scale - finger.y)
            } ?? .zero
        hold.grab = grab
        // Over an action the bubble eases onto the finger, so the action it's on is clear.
        let pull = hold.over == nil ? 1 : NudgeMotion.Hold.pullOverAction
        let point = CGPoint(x: finger.x + grab.width * pull, y: finger.y + grab.height * pull)
        let under = HoldAction.over(
            CGPoint(x: finger.x, y: finger.y - NudgeMotion.Hold.stageTop), among: HoldAction.actions(for: bubble.kind),
            in: stage)
        let (live, startWait) = hold.arming.move(over: under)
        if startWait, let under { wait(on: under, in: hold.token) }
        motion.move(to: CGPoint(x: (point.x - inset) / scale, y: point.y / scale), overAction: live != nil)
        if live != hold.over { show(over: live) }
    }

    /// Lifted already on an action: once it has stayed there 0.3 s, silently, the action is live.
    private func wait(on action: HoldAction, in token: UUID) {
        Task {
            try? await Task.sleep(for: NudgeMotion.armAction)
            guard hold.token == token, hold.arming.waited(on: action) else { return }
            motion.move(to: motion.physics.heldPoint ?? .zero, overAction: true)
            show(over: action)
        }
    }

    private func show(over action: HoldAction?) {
        if action == nil { HoldHaptics.off() } else { HoldHaptics.over() }
        withAnimation(NudgeMotion.Hold.hoverSpring) { hold.over = action }
        onOver?(action)
    }

    /// Let go: on a live action that action happens; anywhere else the bubble springs back to its spot.
    private func letGo(_ id: String, dropping: Bool) {
        guard hold.id == id else { return }
        let action = dropping ? hold.over : nil
        withAnimation(NudgeMotion.Hold.returnSpring) {
            hold = Hold(ended: .now)
            motion.hold(nil)
        }
        onOver?(nil)
        onHolding?(false)
        if let action {
            HoldHaptics.dropped(on: action)
            onDrop?(id, action)
        }
    }

}

/// What a bubble answers to: the hold, a tap, and the same for VoiceOver, Switch Control and Full Keyboard Access
/// (open by default, and the drag's actions by name).
private struct Answers: ViewModifier {
    let hold: Holdable
    let actions: [HoldAction]
    let opens: Bool
    let open: () -> Void
    let openNow: () -> Void
    let drop: (HoldAction) -> Void

    func body(content: Content) -> some View {
        content
            .modifier(hold)
            .simultaneousGesture(TapGesture().onEnded(open), including: opens ? .all : .none)
            .accessibilityAddTraits(opens ? .isButton : [])
            .accessibilityAction { openNow() }
            .accessibilityActions {
                ForEach(actions, id: \.self) { action in Button(action.title) { drop(action) } }
            }
    }
}

/// One bubble's hold (spec F6): held still for 0.2 s it lifts, before the finger moves; moving sooner, or letting go
/// sooner, is a tap or nothing. Each bubble keeps its own record of a hold in progress, so a second finger on another
/// bubble can't end this one. That record resets by itself if iOS cancels the gesture (a call comes in), which is how
/// a cancelled hold lets go instead of leaving the bubble in the air.
private struct Holdable: ViewModifier {
    let enabled: Bool
    let space: String
    /// Lifted (nil), then the finger in `space` as it moves.
    let onMove: (CGPoint?) -> Void
    let onEnd: () -> Void
    let onCancel: () -> Void
    @GestureState private var holding = false

    func body(content: Content) -> some View {
        content
            .gesture(gesture, including: enabled ? .all : .none)
            .onChange(of: holding) { _, now in if !now { onCancel() } }
    }

    private var gesture: some Gesture {
        let delay = NudgeMotion.holdToLift.components
        return LongPressGesture(
            minimumDuration: Double(delay.seconds) + Double(delay.attoseconds) / 1e18,
            maximumDistance: NudgeMotion.Hold.stillWithin
        )
        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(space)))
        .updating($holding) { value, state, _ in
            if case .second(true, _) = value { state = true }
        }
        .onChanged { value in
            guard case .second(true, let drag) = value else { return }
            onMove(drag?.location)
        }
        .onEnded { value in
            guard case .second(true, _) = value else { return }
            onEnd()
        }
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

    func arrange(_ ids: [String], on spots: [CGPoint], entry: CGPoint, floor: CGFloat) {
        physics.arrange(ids, on: spots, entry: entry, floor: floor)
        wake()
    }

    /// Picks a bubble up, or with nil lets go of it.
    func hold(_ id: String?, radius: CGFloat? = nil) {
        physics.hold(id, radius: radius)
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

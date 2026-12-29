import NudgeUI
import QuartzCore
import SwiftUI

/// Today's bubbles on the board, each where `BubblePhysics` has it this frame: drifting to its spot, bobbing there,
/// nudging its neighbours out of the way, and moving to the nearest open spot when another leaves (spec F3). Holding
/// one still for 0.2 s lifts it, to drag onto an action (spec F6). More than fit scroll sideways on a strip. One line
/// under them shows the hint, or "N more ›" and "↺ Back to start". With Reduce Motion on they sit still on their spots.
struct FloatingBubbles: View {
    /// Today's open bubbles, most important first.
    let bubbles: [Bubble]
    /// A cluster's spots: each one's centre on the board, most prominent first.
    let spots: [CGPoint]
    /// The board's size in its own points, and how much it's scaled to fit the screen.
    let board: CGSize
    let scale: CGFloat
    /// The space the board is drawn in, on screen: the board sits across its middle.
    let area: CGSize
    /// That space's top left in `TodayView.space`, leaving out the slide between days.
    let origin: CGPoint
    /// The hold stage on screen (`HoldLayout`): from `stageTop` below the board's top down to the tab bar.
    let stage: CGSize
    var onOpen: ((String) -> Void)?
    /// Dropping a bubble on an action, by its id; nil when there's nothing to do, and then nothing lifts.
    var onDrop: ((String, HoldAction) -> Void)?
    /// A later day's board: a promise there has only Did it and Call it off, and a nudge nothing to drop on,
    /// so it doesn't lift (`HoldAction.actions(for:laterDay:)`).
    var laterDay = false
    /// Promises still being saved (`TodayView.stillPromising`).
    var stillPromising: Set<String> = []
    /// The done moment to play, and where to play it, in `TodayView.space`: where its bubble was, or for Kept your
    /// word the board's middle.
    var moment: TodayStore.Moment?
    var onMoment: ((TodayStore.Moment, @escaping () -> CGPoint) -> Void)?
    /// The live action the held bubble is over, or nil, and which bubble: Today shows its words at the top of the screen.
    var onOver: ((_ action: HoldAction?, _ held: String?) -> Void)?
    /// A bubble was picked up (true) or let go (false): Today hides the tray and dims the strip while one is held.
    var onHolding: ((Bool) -> Void)?
    /// The hint, while it holds the line under the bubbles; Today picks its words and times it.
    var hint: (systemImage: String, text: String)?
    /// The strip was swiped: a hint showing ends at once.
    var onScroll: (() -> Void)?
    /// A sideways swipe that changes day (spec Q25), with how far the finger has gone and whether it has let go; nil
    /// where there are no other days.
    var onSwipe: ((CGFloat, Bool) -> Void)?
    /// Another day sliding in: its bubbles appear already in place instead of growing in (only the first time; a
    /// bubble added later still grows in).
    var arrivesInPlace = false
    /// Whether a bubble was sent to another day, by its id: asked as it leaves, so Today floats it into
    /// that day's pill instead of it swelling away here.
    var sentAway: (String) -> Bool = { _ in false }
    /// A sent bubble left the board, and where it was: Today draws it on its way from there.
    var onSentAway: ((SentBubble) -> Void)?

    @State private var motion = BubbleMotion()
    /// Today is the tab showing (spec 009).
    @Environment(\.tabShown) private var shown
    @State private var hold = Hold()
    /// Scrolling the strip with a finger now.
    @State private var scrolling = false
    /// A finger is on the board's sideways drag. It resets by itself if iOS cancels the drag (the phone locks), which
    /// ends the scroll instead of leaving bubble taps blocked, and settles a day swipe back.
    @GestureState private var swiping = false
    /// When the last scroll ended: the finger lifting off a swipe isn't also a tap on a bubble.
    @State private var scrollEnded = Date.distantPast
    /// This drag is changing day, not scrolling.
    @State private var paging = false
    /// Where the finger was when this drag turned from scrolling into changing day: the day swipe counts from there.
    @State private var pageBase: CGFloat = 0
    /// The bubbles as last drawn: in the redraw that takes some away, those leaving are these less `bubbles`.
    @State private var shownIds: [String] = []
    private var leaving: [String] { shownIds.filter { id in !bubbles.contains { $0.id == id } } }
    /// The board has placed its first bubbles.
    @State private var placed = false
    /// The board's width on screen: the strip runs the screen's whole width, even when the board is scaled to fit.
    @State private var width: CGFloat = 0
    /// This view's size, for where an answered bubble swells from.
    @State private var bounds: CGSize = .zero
    /// One hold-and-drop done, ever: Today's hint about dragging has done its job. One scroll done, ever: the "N more"
    /// pill stops stretching and the peeking bubble stops nudging in.
    @AppStorage("today.heldOnce") private var heldOnce = false
    @AppStorage("today.scrolledOnce") private var scrolledOnce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The line under the bubbles is as tall as the strip's pill, which grows with larger text.
    @ScaledMetric(relativeTo: .footnote) private var lineHeight: CGFloat = StripPill.height
    /// The lowest a strip bubble's bottom comes, in the board's points: above the "N more" pill, with a clear gap above
    /// and below it.
    private var stripFloor: CGFloat { height - (lineHeight + 2 * NudgeSpace.underBubbles) / max(scale, 0.1) }

    /// The lowest a cluster bubble's bottom comes: as far above the reminders tray, or the hint's words while they show,
    /// as the board's top is below the day strip's buttons. So halfway down the board is halfway down the clear space.
    private func clusterFloor(hint: Bool) -> CGFloat {
        // The tray starts `s` below the board. The hint's words reach about `s` above the middle of their line.
        let under = hint ? NudgeSpace.underBubbles + lineHeight / 2 + NudgeSpace.s : -NudgeSpace.s
        return height - (under + NudgeChrome.underDays) / max(scale, 0.1)
    }

    /// From the board's top to its end on screen, in the board's points: more than the board's own height on a phone with
    /// room to spare, where bubbles kept to the board would sit too high.
    private var height: CGFloat { max(board.height, area.height / max(scale, 0.1)) }

    /// The bubble being held and what it's over.
    private struct Hold {
        var id: String?
        var over: HoldAction?
        var arming = HoldArming()
        /// From the finger to the bubble's centre where it was picked up, in screen points.
        var grab: CGSize?
        /// Where the finger has the bubble now, in this view's points: it's drawn here straight away, as the prototype
        /// draws its drag point, not a display frame later when the physics has caught up (Tim, 2026-12-14: "sometimes
        /// it doesn't drag properly").
        var point: CGPoint?
        /// The finger itself, in this view's points: what's tested against the pills.
        var finger: CGPoint?
        /// When the last hold ended: the tap that ends a hold isn't also a tap on the bubble.
        var ended = Date.distantPast
        /// This hold, so a wait begun on an earlier one can't arm it.
        var token = UUID()
    }

    /// Where the hold stage drew each action's pill, on the stage.
    @State private var pills: [HoldAction: CGRect] = [:]
    /// Bumped to squash a bubble once: as it's lifted, and as it lands back home.
    @State private var squashes: [String: Int] = [:]

    private static let space = "bubbles"

    /// How far in from the left the board starts: it's centred when the space is wider than it (a short phone, or
    /// larger text, scales it to the height). The strip already runs the space's whole width, so it starts at the edge.
    private var inset: CGFloat {
        motion.scrolls ? 0 : HoldLayout.boardInset(area: area, board: board, scale: scale)
    }

    var body: some View {
        let held = bubbles.first { $0.id == hold.id }
        ZStack(alignment: .topLeading) {
            if let held {
                HoldFriend(bubble: held, stage: stage).offset(y: NudgeMotion.Hold.stageTop)
            }
            ForEach(bubbles) { bubble in
                let isHeld = bubble.id == hold.id
                BubbleView(bubble)
                    .environment(\.nudgeGlassAsPicture, true)
                    // Its laid-out width, before the board's scale: what it pushes the others away with.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        motion.setRadius($0 / 2, for: bubble.id)
                    }
                    .contentShape(Circle())
                    .modifier(answers(bubble))
                    .modifier(Squash(trigger: squashes[bubble.id] ?? 0, still: reduceMotion))
                    .modifier(
                        Floats(
                            bubble: bubble, motion: motion, scale: scale, inset: inset, bounds: bounds, isHeld: isHeld,
                            overAction: isHeld && hold.over != nil, finger: isHeld ? hold.point : nil,
                            sentAway: sentAway, reduceMotion: reduceMotion))
            }
            if let held {
                HoldStage(actions: actions(for: held), over: hold.over, stage: stage) {
                    let actions = self.actions(for: held)
                    let wasMeasured = actions.allSatisfy { pills[$0] != nil }
                    pills[$0] = $1
                    // Lifted on an action and held still: no move comes, so the finger is tested as the last pill is
                    // measured, which starts its wait. Only then: a pill that moves later doesn't retest.
                    if !wasMeasured, actions.allSatisfy({ pills[$0] != nil }), let finger = hold.finger {
                        aim(held, at: finger)
                    }
                }
                .offset(y: NudgeMotion.Hold.stageTop).zIndex(20_000)
            }
        }
        // An answered bubble leaves on `leave`; one sent to another day goes at once, as Today draws it floating away.
        .animation(
            leaving.contains(where: sentAway) && !reduceMotion ? nil : NudgeMotion.Hold.leave, value: bubbles.map(\.id)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            UnderBubbles(
                motion: motion, hint: hint, held: hold.id != nil, height: lineHeight, reduceMotion: reduceMotion
            )
            .padding(.bottom, NudgeSpace.underBubbles)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(scrollGesture, including: !motion.scrolls && onSwipe == nil ? .subviews : .all)
        // VoiceOver's three-finger swipe moves the strip along by three bubbles.
        .accessibilityScrollAction { edge in
            guard motion.scrolls else { return }
            beganScrolling()
            motion.page(by: edge == .leading ? -3 : 3)
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            bounds = $0
            width = $0.width
        }
        .onChange(of: seat, initial: true) { motion.seat = seat }
        .onChange(of: moment?.id) {
            // A Task, so the bubble's leaving (the same change) is arranged first and its last place is known. Kept
            // from a card on another tab, it doesn't play out of sight.
            guard let moment, shown else { return }
            Task { @MainActor in play(moment) }
        }
        .onChange(of: bubbles.map(\.id), initial: true) { old, ids in
            shownIds = ids
            // Before `arrange` lets the board forget where it was.
            for id in old where !ids.contains(id) && sentAway(id) {
                if let sent = sent(id) { onSentAway?(sent) }
            }
            let fresh = old.isEmpty || ids.count > old.count + 1
            // A fresh strip mid-swipe (the board read again): the old scroll ends, and the finger's next move starts a
            // new one on the new strip from where it is, instead of carrying the old swipe's travel onto it.
            if fresh { endScrolling(velocity: 0) }
            arrange(ids, fresh: fresh)
            // The held one left (saved elsewhere, or the board read again): nothing is held any more.
            if let id = hold.id, !ids.contains(id) {
                hold = Hold(ended: .now)
                // The next hold measures the pills again: the layout may change before it.
                pills = [:]
                onOver?(nil, nil)
                onHolding?(false)
            }
        }
        // Larger text or a new width rescales the board: the floor and the strip move with it.
        .onChange(of: [scale, width, area.height, lineHeight, hint == nil ? 0 : 1]) {
            arrange(bubbles.map(\.id), fresh: false)
        }
        // iOS cancelled the drag (the phone locked): a swipe to another day springs back, a scroll stops.
        .onChange(of: swiping) { _, now in
            guard !now else { return }
            if paging {
                paging = false
                onSwipe?(0, true)
            }
            endScrolling(velocity: 0)
        }
        .onChange(of: reduceMotion, initial: true) { _, on in motion.setStill(on) }
        // The frame loop runs only while Today shows: not under a pushed page (Settings), nor while another tab shows,
        // where Today stays mounted (spec 009).
        .onAppear { if shown { motion.start() } }
        .onChange(of: shown) { _, shown in
            if shown {
                motion.start()
            } else {
                // A second finger took another tab mid-hold: the bubble goes home, nothing is dropped out of sight.
                if let id = hold.id { letGo(id, dropping: false) }
                motion.stop()
            }
        }
        .onDisappear { motion.stop() }
    }

    /// A new bubble counts as coming in from off the right edge, at half height. No bubble goes below the floor. More
    /// than fit go on the strip, across the screen's whole width.
    private func arrange(_ ids: [String], fresh: Bool) {
        let entry = CGPoint(x: board.width * 1.2, y: board.height / 2)
        motion.layOut(
            ids,
            in: BubbleMotion.Room(
                spots: spots, entry: entry, width: board.width, floor: clusterFloor(hint: hint != nil),
                fullFloor: clusterFloor(hint: false),
                inset: HoldLayout.boardInset(area: area, board: board, scale: scale) / max(scale, 0.1),
                strip: CGSize(width: max(board.width, width / max(scale, 0.1)), height: stripFloor)),
            fresh: fresh, teasing: !scrolledOnce, inPlace: arrivesInPlace && !placed)
        placed = true
    }

    /// Where bubble `id` is on screen, in `TodayView.space`, and how big; nil once the board has let it go.
    private func sent(_ id: String) -> SentBubble? {
        guard let node = motion.physics.body(id), node.radius > 0 else { return nil }
        let here = onScreen(node.position)
        return SentBubble(
            id: id, at: CGPoint(x: origin.x + here.x, y: origin.y + here.y), scale: scale * node.scale,
            width: 2 * node.radius)
    }

    /// A point on the board, in the board's points, on screen in this view.
    private func onScreen(_ point: CGPoint) -> CGPoint { CGPoint(x: inset + point.x * scale, y: point.y * scale) }

    private var seat: BoardSeat { BoardSeat(origin: origin, area: area, board: board, scale: scale) }

    private func play(_ moment: TodayStore.Moment) {
        onMoment?(moment) {
            let middle = CGPoint(x: board.width / 2, y: board.height * 0.42)
            let at =
                switch moment.kind {
                case .done: motion.physics.position(of: moment.bubbleId) ?? middle
                case .keptYourWord: middle
                }
            return motion.seat.onScreen(at, onStrip: motion.strip != nil)
        }
    }

    // MARK: Hold and drop (spec F6)

    /// Holding it to drag onto an action, tapping it to open it, and both for VoiceOver.
    private func answers(_ bubble: Bubble) -> some ViewModifier {
        Answers(
            hold: Holdable(
                enabled: !actions(for: bubble).isEmpty && shown, space: Self.space,
                onMove: { finger in
                    // One bubble at a time: a second finger on another bubble lifts nothing. Nothing lifts on Today
                    // hidden under another tab (a second finger took it mid-hold).
                    guard shown, hold.id == nil || hold.id == bubble.id else { return }
                    if hold.id != bubble.id { lift(bubble) }
                    if let finger { move(bubble, to: finger) }
                },
                onEnd: { letGo(bubble.id, dropping: true) },
                onCancel: { letGo(bubble.id, dropping: false) }),
            actions: actions(for: bubble),
            opens: onOpen != nil && isMade(bubble),
            open: { open(bubble) },
            openNow: { onOpen?(bubble.id) },
            drop: {
                heldOnce = true
                onDrop?(bubble.id, $0)
            })
    }

    /// Not a promise Nudge is still asking about, nor one still being saved.
    private func isMade(_ bubble: Bubble) -> Bool { !bubble.asking && !stillPromising.contains(bubble.id) }

    /// What a bubble can be dropped on here: nothing when there's nothing to do, or it isn't a promise yet.
    private func actions(for bubble: Bubble) -> [HoldAction] {
        onDrop == nil || !isMade(bubble) ? [] : HoldAction.actions(for: bubble, laterDay: laterDay)
    }

    private func open(_ bubble: Bubble) {
        guard hold.id == nil, Date.now.timeIntervalSince(hold.ended) > 0.3, !scrolling, !paging,
            Date.now.timeIntervalSince(scrollEnded) > 0.3, let onOpen
        else { return }
        DoneHaptics.shared.play(.tick)
        onOpen(bubble.id)
    }

    private func lift(_ bubble: Bubble) {
        // Lifted while a scroll had begun (the finger crept, then held still), or while a flick still runs: the strip
        // stops where it is, so the bubble under the finger doesn't slide off and fade.
        if scrolling {
            scrolling = false
            motion.scrollEnded(velocity: 0)
        }
        motion.stopScroll()
        HoldHaptics.lift()
        onHolding?(true)
        squashes[bubble.id, default: 0] += 1
        withAnimation(NudgeMotion.Hold.liftSpring) {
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
        hold.point = point
        hold.finger = finger
        aim(bubble, at: finger)
    }

    /// Tests the finger against the bubble's pills: the action under it goes live (or starts its wait), and the bubble
    /// is moved to where the finger has it.
    private func aim(_ bubble: Bubble, at finger: CGPoint) {
        guard let point = hold.point else { return }
        // Only this bubble's pills: a frame left from another kind's (Call it off) isn't one of them.
        let actions = self.actions(for: bubble)
        let drawn = pills.filter { actions.contains($0.key) }
        // Until the stage has drawn every pill (the first move comes with the lift, before the stage is up), nothing is
        // tested: a pill not yet measured would read as "clear of every action" and skip the wait for one lifted on it.
        var live = hold.over
        if drawn.count == actions.count {
            let under = HoldAction.over(CGPoint(x: finger.x, y: finger.y - NudgeMotion.Hold.stageTop), pills: drawn)
            let move = hold.arming.move(over: under)
            live = move.live
            if move.startWait, let under { wait(on: under, in: hold.token) }
        }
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
        onOver?(action, hold.id)
    }

    /// Let go: on a live action that action happens; anywhere else the bubble springs back to its spot.
    private func letGo(_ id: String, dropping: Bool) {
        guard hold.id == id else { return }
        let action = dropping ? hold.over : nil
        // Measured afresh for the next hold: larger text or a new width moves the pills.
        pills = [:]
        withAnimation(NudgeMotion.Hold.returnSpring) {
            hold = Hold(ended: .now)
            motion.hold(nil)
        }
        onOver?(nil, nil)
        onHolding?(false)
        // Home again (let go anywhere, or on Promise or Call it off, which open a sheet): it squashes as it lands.
        let kind = bubbles.first { $0.id == id }?.kind
        if kind.flatMap({ action?.leavesTheBoard($0) }) != true { squashes[id, default: 0] += 1 }
        if let action {
            HoldHaptics.dropped(on: action)
            heldOnce = true
            onDrop?(id, action)
        }
    }

    // MARK: Scrolling (spec F3)

    /// A sideways drag anywhere on the board scrolls the strip, which stays under the finger. One soft bump at each end.
    /// Never while a bubble is held, or just after one was let go.
    private var scrollGesture: some Gesture {
        // In screen points: the bubbles move under the finger, so the board's own points would fight the drag.
        // It starts only past the hold's stillness, so a finger still enough to lift a bubble never scrolls first.
        DragGesture(minimumDistance: NudgeMotion.Hold.stillWithin, coordinateSpace: .global)
            .onChanged { drag in
                guard hold.id == nil, Date.now.timeIntervalSince(hold.ended) > 0.3 else { return }
                // One rule (spec Q25): bubbles that scroll go first; at their end the same swipe goes on to the next day.
                let strip = motion.strip
                let atStart = strip?.atFirst ?? true
                let atEnd = strip?.atLast ?? true
                let pastEnds = DayPaging.pastEnds(
                    drag.translation.width, hasStrip: strip != nil, atStart: atStart, atEnd: atEnd)
                // Scrolled on past the strip's end, clearly sideways: the strip settles at its end and the same swipe
                // goes on to change day.
                if let strip, onSwipe != nil, scrolling,
                    DayPaging.handsOver(
                        drag.translation, pastStripEnd: strip.scroll > strip.maxScroll || strip.scroll < strip.minScroll
                    )
                {
                    endScrolling(velocity: 0)
                    // Settled right at its end, so a swipe turned back scrolls the bubbles and doesn't hand over again.
                    motion.settleStrip()
                    paging = true
                    pageBase = drag.translation.width
                }
                // Changing day, then turned back toward bubbles still to see: the board settles and they scroll first.
                if paging,
                    DayPaging.turnsBack(
                        drag.translation.width - pageBase, hasStrip: strip != nil, atStart: atStart, atEnd: atEnd)
                {
                    paging = false
                    onSwipe?(0, false)
                    scrolling = true
                    beganScrolling(at: drag.translation.width)
                }
                if let onSwipe, paging || (!scrolling && pastEnds) {
                    if !paging {
                        guard DayPaging.clearlySideways(drag.translation) else { return }
                        paging = true
                        pageBase = 0
                    }
                    onSwipe(drag.translation.width - pageBase, false)
                    return
                }
                guard strip != nil else { return }
                if !scrolling {
                    // Only a sideways drag scrolls: one down the board leaves the strip and its pill be.
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    scrolling = true
                    beganScrolling(at: drag.translation.width)
                }
                if motion.scroll(travel: onStrip(drag.translation.width)) { ScrollHaptics.end() }
            }
            .updating($swiping) { _, state, _ in state = true }
            .onEnded { drag in
                if paging {
                    paging = false
                    scrollEnded = .now
                    onSwipe?(drag.translation.width - pageBase, true)
                    return
                }
                endScrolling(velocity: onStrip(drag.velocity.width))
            }
    }

    /// How far the finger went, for the strip, which stays under it on a phone that draws the board smaller too.
    private func onStrip(_ travel: CGFloat) -> CGFloat { travel / max(scale, 0.1) }

    /// A scroll began, by a finger or VoiceOver: someone has scrolled once, and a hint showing ends.
    private func beganScrolling(at travel: CGFloat = 0) {
        scrolledOnce = true
        onScroll?()
        motion.scrollBegan(at: onStrip(travel))
    }

    private func endScrolling(velocity: CGFloat) {
        guard scrolling else { return }
        scrolling = false
        scrollEnded = .now
        motion.scrollEnded(velocity: velocity)
    }
}

/// Where a bubble is, how big and how clear. This alone is read again each frame while the bubbles move, so their words
/// and glass aren't built again.
private struct Floats: ViewModifier {
    let bubble: Bubble
    let motion: BubbleMotion
    let scale: CGFloat
    let inset: CGFloat
    /// The bubbles' view's size.
    let bounds: CGSize
    let isHeld: Bool
    let overAction: Bool
    /// Where the finger has it while it's held.
    let finger: CGPoint?
    let sentAway: (String) -> Bool
    let reduceMotion: Bool
    @State private var last = Last()

    /// How it was last: answered, it's gone from the physics at once, and swells and fades from there.
    private final class Last {
        private var seen: (node: BubblePhysics.Body?, inFront: Bool, faint: Bool) = (nil, false, false)
        func known(_ id: String, in physics: BubblePhysics) -> (
            node: BubblePhysics.Body?, inFront: Bool, faint: Bool
        ) {
            if let node = physics.body(id) {
                seen = (node, physics.held == id || physics.landing == id, physics.isFaint(id))
            }
            return seen
        }
    }

    func body(content: Content) -> some View {
        let (node, inFront, faint) = last.known(bubble.id, in: motion.physics)
        let position = node?.position ?? .zero
        let here = CGPoint(x: inset + position.x * scale, y: position.y * scale)
        let lift = isHeld ? NudgeMotion.Hold.liftScale * (overAction ? NudgeMotion.Hold.overAction : 1) : 1
        // Picked up, any bubble becomes the same size on screen, whatever its words (the motion prototype).
        let radius = node?.radius ?? 0
        let size = isHeld && radius > 0 ? NudgeMotion.Hold.heldSize / (2 * radius) : scale * (node?.scale ?? 1)
        content
            .scaleEffect(size * lift)
            // Only the dimming takes this ease: the held one's size keeps the lift and return springs.
            .animation(NudgeMotion.Hold.stagedFade) {
                $0.opacity(faint ? NudgeMotion.Hold.stagedOpacity : 1)
            }
            .opacity(node?.opacity ?? 0)
            .position(finger ?? here)
            // The held one over the others (under the stage's pills), and on its way home; the rest by `depth`.
            .zIndex(isHeld || inFront ? 10_000 : node?.depth ?? 0)
            // `position` fills the board, so the bubble's own point on it anchors how it leaves.
            .transition(
                Leaving(
                    id: bubble.id, asking: bubble.asking, sentAway: sentAway,
                    at: UnitPoint(x: here.x / max(bounds.width, 1), y: here.y / max(bounds.height, 1)),
                    reduceMotion: reduceMotion)
            )
            // Off the strip's ends, faded away: not there to touch.
            .allowsHitTesting(isHeld || (node?.opacity ?? 0) > 0.5)
    }
}

/// The one line under the bubbles, centred above the tray (spec F3): the hint while it's on, otherwise the strip's
/// pill, "N more ›" and "↺ Back to start" while scrolled. Nothing while a bubble is held. Changes fade.
private struct UnderBubbles: View {
    let motion: BubbleMotion
    let hint: (systemImage: String, text: String)?
    let held: Bool
    let height: CGFloat
    let reduceMotion: Bool

    var body: some View {
        let strip = motion.strip
        let showing = BottomLine.showing(
            hintDue: hint != nil && strip?.hasPill != false, more: strip?.hasPill ?? false,
            scrolled: !(strip?.atStart ?? true),
            held: held)
        ZStack {
            switch showing {
            case .hint:
                if let hint { HintLine(systemImage: hint.systemImage, text: hint.text).transition(.opacity) }
            case .more, .backToStart:
                if let strip {
                    StripPill(
                        count: strip.more, scrolled: showing == .backToStart,
                        teasing: strip.teasing, backToStart: { motion.glideToStart() }
                    )
                    // With Reduce Motion it fades only (from CodeRabbit).
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
                }
            case .nothing:
                EmptyView()
            }
        }
        .frame(minHeight: height)
        .padding(.horizontal, NudgeSpace.page)
        .animation(NudgeMotion.settle, value: showing)
        .nudgeFadesUnderGlass()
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
            .accessibilityAction { if opens { openNow() } }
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

/// One soft bump when scrolling the bubbles pushes past an end.
@MainActor enum ScrollHaptics {
    static func end() { DoneHaptics.shared.play(.bump) }
}

/// Where the board sits in `TodayView.space` once it's still (not the slide between days), and how much it's scaled.
struct BoardSeat: Equatable {
    var origin = CGPoint.zero
    var area = CGSize.zero
    var board = CGSize.zero
    var scale: CGFloat = 1

    /// A point on the board, in the board's points, in `TodayView.space`. The strip starts at the screen's edge.
    func onScreen(_ point: CGPoint, onStrip: Bool) -> CGPoint {
        let inset = onStrip ? 0 : HoldLayout.boardInset(area: area, board: board, scale: scale)
        return CGPoint(x: origin.x + inset + point.x * scale, y: origin.y + point.y * scale)
    }
}

/// Runs `BubblePhysics` (and, for more than fit, `BubbleStrip`) once a frame while Today shows: at up to 120 fps while
/// bubbles move, 30 fps while they only float, and not at all while nothing moves (Reduce Motion).
@MainActor @Observable final class BubbleMotion: NSObject {
    private(set) var physics = BubblePhysics()
    /// Where the board is now. Stars held back by a sheet ask for it when they play, and the board may have moved.
    @ObservationIgnored var seat = BoardSeat()
    /// More bubbles than fit: the strip they scroll on (spec F3); nil while they sit in a cluster.
    private(set) var strip: BubbleStrip? {
        didSet { if scrolls != (strip != nil) { scrolls = strip != nil } }
    }
    /// Whether they're on the strip: unlike `strip`, it doesn't change with every frame of a swipe.
    private(set) var scrolls = false
    /// The ids the strip was last laid out for, in the server's order: the same ids in a new order (one became more
    /// important) rearrange it; the very same list (a rescale) keeps its places and the scroll.
    @ObservationIgnored private var stripIDs: [String] = []
    @ObservationIgnored private var link: CADisplayLink?
    /// What was last laid out, to do it again if a bubble's size turns out to change whether they fit.
    @ObservationIgnored private var laidOut: (ids: [String], room: Room, teasing: Bool)?
    /// Whether the first four fit together. Kept while a new one isn't measured yet, so nothing moves twice.
    @ObservationIgnored private var fits = true

    /// The room the bubbles have, in the board's points.
    struct Room {
        /// A cluster's spots, its width and its floor; and the floor while no hint shows, which says whether they fit, so
        /// a hint coming or going never moves them onto the strip, and is how high a strip with no line under it is.
        let spots: [CGPoint]
        /// Where a new bubble comes from.
        let entry: CGPoint
        let width: CGFloat
        let floor: CGFloat
        let fullFloor: CGFloat
        /// How far in from the strip's left edge (the screen's) the cluster's board starts.
        let inset: CGFloat
        /// The strip's width, and its height above its floor.
        let strip: CGSize
    }

    /// Four or fewer that fit sit in a cluster; any more go on the strip, and so do fewer that don't fit (spec F3).
    func layOut(_ ids: [String], in room: Room, fresh: Bool, teasing: Bool, inPlace: Bool) {
        laidOut = (ids, room, teasing)
        fits = theyFit(ids, in: room)
        let scrolls = ids.count > 4 || !fits
        // From the strip (at the screen's edge) to the centred cluster, or back: the board's points start somewhere
        // else, so every bubble moves by the difference and stays where it is on screen until it goes to its spot.
        if scrolls != (strip != nil) { shift(by: scrolls ? room.inset : -room.inset) }
        if scrolls {
            // Four or fewer have no line under them, so they have the cluster's whole height.
            let zone = CGSize(width: room.strip.width, height: ids.count > 4 ? room.strip.height : room.fullFloor)
            arrangeStrip(
                ids, zone: zone, entry: room.entry, floor: zone.height, fresh: fresh, teasing: teasing,
                inPlace: inPlace, wide: !fits)
        } else {
            arrange(
                ids, on: room.spots, entry: room.entry, floor: room.floor, width: room.width, inPlace: inPlace)
        }
    }

    private func theyFit(_ ids: [String], in room: Room) -> Bool {
        physics.fits(Array(ids.prefix(4)), on: room.spots, floor: room.fullFloor, width: room.width) ?? fits
    }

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

    /// Moves every bubble sideways by `dx` board points, where it is and where it rests.
    func shift(by dx: CGFloat) {
        physics.shift(by: dx)
        wake()
    }

    func arrange(_ ids: [String], on spots: [CGPoint], entry: CGPoint, floor: CGFloat, width: CGFloat, inPlace: Bool) {
        strip = nil
        physics.arrange(ids, on: spots, entry: entry, floor: floor, width: width, inPlace: inPlace)
        physics.settle()
        wake()
    }

    /// The bubbles go on the strip in `zone`, laid out fresh when the strip is new or many came at once,
    /// otherwise with the least movement and a glide back to the start. The same bubbles on a rescaled board keep their
    /// places and the scroll.
    func arrangeStrip(
        _ ids: [String], zone: CGSize, entry: CGPoint, floor: CGFloat, fresh: Bool, teasing: Bool, inPlace: Bool,
        wide: Bool = false
    ) {
        let old = fresh || strip?.wide != wide ? nil : strip
        let renew = old == nil
        // Laid out fresh, it starts again at the start.
        var next = old ?? BubbleStrip(zone: zone, wide: wide)
        next.zone = zone
        next.radii = physics.radii
        next.still = physics.still
        next.teasing = next.teasing && teasing
        let same = !renew && stripIDs == ids
        let order =
            wide
            ? ids
            : renew
                ? BubbleStrip.firstOrder(ids)
                : same ? next.order : next.rearranged(ids, at: { [physics] in physics.position(of: $0) })
        next.set(order, glideToStart: !renew && !same)
        strip = next
        stripIDs = ids
        physics.arrange(
            order, on: order.indices.map { next.target($0).spot }, entry: entry, floor: floor, inOrder: true,
            inPlace: inPlace)
        follow()
        physics.settle()
        wake()
    }

    /// Where the finger already was when this scroll began (in a drag that started just after a hold ended, or on a
    /// strip since replaced): the strip follows only the travel after that, so it doesn't jump.
    private var scrollBase: CGFloat = 0

    /// Scrolling the strip with a finger: began, moved `travel` points or `units` bubbles since it went down, let go.
    func scrollBegan(at travel: CGFloat = 0) {
        scrollBase = travel
        strip?.dragBegan()
        wake()
    }

    func scroll(travel: CGFloat) -> Bool {
        guard let strip else { return false }
        // A new strip took this one's place mid-swipe.
        if !strip.dragging { scrollBegan(at: travel) }
        return scroll(by: -(travel - scrollBase) / strip.travelPerBubble)
    }

    /// Returns true the first time the finger pushes past an end, for the soft bump.
    func scroll(by units: Double) -> Bool {
        defer { wake() }
        return moveStrip { $0.dragChanged(units) } ?? false
    }

    /// Let go, the finger moving `velocity` points a second.
    func scrollEnded(velocity: CGFloat) {
        if let strip { self.strip?.dragEnded(velocity: -velocity / strip.travelPerBubble) }
        wake()
    }

    /// VoiceOver's swipe. Big bubbles glide there: no finger is moving them.
    func page(by units: Double) {
        let from = strip?.scroll ?? 0
        if strip?.wide != true { _ = scroll(by: units) }
        scrollEnded(velocity: 0)
        if strip?.wide == true { strip?.glide(to: from + units) }
    }

    func stopScroll() {
        strip?.stop()
        wake()
    }

    func settleStrip() {
        // Not `moveStrip`: past its end, the bubbles spring back.
        strip?.clampToEnds()
        follow()
        wake()
    }

    func glideToStart() {
        guard let start = strip?.minScroll else { return }
        strip?.glide(to: start)
        wake()
    }

    /// Moves the strip along, and its bubbles with it.
    @discardableResult private func moveStrip<T>(_ move: (inout BubbleStrip) -> T) -> T? {
        guard var next = strip else { return nil }
        let before = next.travelled
        let result = move(&next)
        strip = next
        follow(carriedBy: before - next.travelled)
        return result
    }

    private func follow(carriedBy dx: CGFloat = 0) {
        guard let strip else { return }
        physics.follow(
            Dictionary(strip.order.enumerated().map { ($1, strip.target($0)) }, uniquingKeysWith: { a, _ in a }),
            carriedBy: dx)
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
        // Drawn part way between two pixels as it floats, the same bubble measures a hair wider or narrower.
        if let known = physics.radii[id], abs(known - radius) < 1 { return }
        physics.setRadius(radius, for: id)
        strip?.radii = physics.radii
        if let laidOut, theyFit(laidOut.ids, in: laidOut.room) != fits {
            layOut(laidOut.ids, in: laidOut.room, fresh: false, teasing: laidOut.teasing, inPlace: false)
        }
        physics.settle()
        wake()
    }

    func setStill(_ still: Bool) {
        physics.still = still
        strip?.still = still
        wake()
    }

    private func wake() { link?.isPaused = false }

    @objc private func tick(_ link: CADisplayLink) {
        // One frame's time, never more than a 30 fps frame, so a slow frame doesn't make a jump.
        let pace = step(min(link.targetTimestamp - link.timestamp, 1.0 / 30))
        let range =
            switch pace {
            case .full: CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            case .float, .none: CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
            }
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
        link.isPaused = pace == .none
    }

    /// One frame: the strip, its bubbles with it, then each bubble's own movement.
    func step(_ dt: Double) -> BubblePhysics.Pace {
        moveStrip { $0.step(dt) }
        let pace = physics.step(dt)
        return strip?.moving == true ? .full : pace
    }
}

/// A bubble's squash as it's lifted and as it lands: wider and flatter, then taller, then round with a bounce (the
/// motion prototype's keyframes). None with Reduce Motion.
private struct Squash: ViewModifier {
    let trigger: Int
    let still: Bool

    private struct Stretch {
        var x: CGFloat = 1
        var y: CGFloat = 1
    }

    func body(content: Content) -> some View {
        if still {
            content
        } else {
            content.keyframeAnimator(initialValue: Stretch(), trigger: trigger) { content, s in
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
        }
    }
}

/// A bubble sent to another day as it left the board: its middle in `TodayView.space`, its scale on screen, and its
/// laid-out width before that scale.
struct SentBubble: Equatable {
    let id: String
    let at: CGPoint
    let scale: CGFloat
    let width: CGFloat
}

/// How a bubble leaves the board. Answered, it swells a little where it is and fades (the prototype's); with Reduce
/// Motion it only fades. Sent to another day, it goes at once: Today draws it floating into that day's
/// pill. Which is asked as it leaves (`sentAway`): the send comes in the same change that takes it off the board, after
/// its last frame here was drawn.
private struct Leaving: Transition {
    let id: String
    /// Nothing was answered: it only fades.
    let asking: Bool
    let sentAway: (String) -> Bool
    /// Its point on the board, as a share of the board.
    let at: UnitPoint
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let swells = phase == .didDisappear && !reduceMotion && !asking && !sentAway(id)
        content
            .scaleEffect(swells ? NudgeMotion.Hold.leaveScale : 1, anchor: at)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

import NudgeUI
import SwiftUI

/// Today (spec F3): the header, the day strip and the bubbles scattered across the board, above the app frame's bottom
/// (spec 009: the action bar, the reminders button and the tabs, drawn by `HomeView`). Bubbles come in the server's order (what it costs to leave them): four or fewer sit in a cluster,
/// the first in the biggest spot top left; five or more scroll sideways, the next one peeking in off the right edge.
struct TodayView: View {
    let date: String
    /// The open bubbles, in the server's order.
    var bubbles: [Bubble]
    /// Today's card in the strip: everyone on today, done bubbles included, with their counts (the server's).
    let todayFaces: [StripFace]
    let streak: Int
    var stars: Int
    var done: Int
    var total: Int
    let days: [StripDay]
    /// The next days' open bubbles, one entry for each of `days`, with its date ("2026-11-29"); empty where there are
    /// no other days to move to.
    var nextDays: [(date: String, bubbles: [Bubble])] = []
    /// Each bubble's friend's pips, by bubble id, from Friends: under their name while it's held. Empty until Friends
    /// has loaded.
    var pips: [String: Int] = [:]
    /// Later days' promises whose Kept your word bonus is still on offer: done now, it ends (Tim, 2026-12-16).
    var bonusOnOffer: Set<String> = []
    /// ≡: opens the drawer.
    var onMenu: () -> Void = {}
    /// Tapping a bubble, by its id; nil when there's nothing to open (the sample).
    var onOpen: ((String) -> Void)?
    /// Dropping a held bubble on an action, by its id; nil when there's nothing to do.
    var onDrop: ((String, HoldAction) -> Void)?
    /// A bubble was lifted: a sheet still waiting to open after the last drop shouldn't come up over this hold.
    var onLift: () -> Void = {}
    /// The day showing changed, as the server's date ("2026-12-17"; nil for today): ＋ Promise opens on it.
    var onDayShown: (String?) -> Void = { _ in }
    /// A day to go to from outside (a tapped notification; 1 is tomorrow); `onWentToDay` says it was taken.
    var goToDay: Int?
    var onWentToDay: () -> Void = {}
    /// The pill under the day strip, if one is showing. A new id of the same kind changes it in place; another kind is
    /// another pill.
    var pill: (id: String, kind: String, view: AnyView)?
    /// The done moment to play over the board (`TodayStore.moment`).
    var moment: TodayStore.Moment?
    /// Today's date, "2026-12-08": the all-clear moment plays once for it.
    var day = ""
    /// Times an answer given here took the last open bubble off Today (`TodayStore.clears`): only these play the
    /// all-clear moment, not a board read again with nothing left (a new day, another phone).
    var clears = 0
    /// The answer that cleared Today is still on its way (`TodayStore.clearing`).
    var clearing = false
    /// Undos tapped (`TodayStore.undos`): the last bubble is on its way back, so the day isn't clear after all.
    var undos = 0
    /// This week's stars, for the stars chip near the week's limit ("770 / 800"); nil when not known.
    var week: Int?
    /// Tapping the stars chip: the stars sheet. Nil where there's none (the sample).
    var onStars: (() -> Void)?
    /// Tapping the streak chip: the streak sheet. Nil where there's none (the sample).
    var onStreak: (() -> Void)?
    /// The streak chip glows while the streak goes up after the check-in (`FinishMoment`).
    var streakGlow = false
    /// A tap or a scroll on the board: the chips after the check-in go.
    var onTouch: () -> Void = {}
    /// Whether a bubble was sent to another day (Not today), by its id (`TodayStore.isSentAway`): it floats into
    /// tomorrow's pill as it leaves (`flies`).
    var sentAway: (String) -> Bool = { _ in false }

    /// Today's own space: where the done moment's stars burst and fly.
    static let space = "today"
    @State private var effects = DoneEffects()
    /// The last open bubble was answered just now, with Today showing (not opened already clear).
    @State private var justCleared = false
    /// A bubble is held (spec F6): the strip dims, and the bottom's row (the action bar and the reminders button) gives
    /// its space to the hold stage.
    @State private var holding = false
    /// The live action the held bubble is over: its words show at the top of the screen.
    @State private var holdOver: HoldAction?
    /// The bubble that's over it.
    @State private var heldOver: String?
    /// The app's frame (absent in the sample): told when a bubble is held, so its row steps aside.
    @Environment(ChromeState.self) private var chrome: ChromeState?
    /// How far below the board bubbles show: over the hidden tray while one is held, and until a bubble let go there
    /// is home again.
    @State private var clipBelow: CGFloat = 0
    /// The board draws over the tray while bubbles can show below it, until the clip is fully home again.
    @State private var boardInFront = false
    /// One hold-and-drop done, ever: the hint under the bubbles has done its job.
    @AppStorage("today.heldOnce") private var heldOnce = false
    /// When the hint last showed (seconds since 1970): at most once a day.
    @AppStorage("today.hintShownAt") private var hintShownAt: Double = 0
    /// The hint holds the line under the bubbles now.
    @State private var hintOn = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    /// Today is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown
    /// The list tab's small line: while Today is hidden its header says it, so on a tab change Today's rolls over to it
    /// as it hides, and back as it shows, in step with the list's header (spec 009).
    @Environment(\.listLine) private var listLine
    /// The day showing: 0 is today, 1 the first of `nextDays` (spec F3, Q25).
    @State private var selected = 0
    /// How far the board follows a swipe to another day, and the swipe itself while it lasts.
    @State private var shift: CGFloat = 0
    @State private var swipe: CGFloat = 0
    @State private var armed = false
    /// When the swipe last clicked crossing the line: the day changing just after doesn't click again.
    @State private var lastClick = Date.distantPast
    /// Changed day at least once: the next day's bubbles appear in place rather than growing in.
    @State private var changedDay = false
    /// The day being slid to, while the board slides: other taps and swipes wait.
    @State private var going: Int?
    /// Counts new boards: a slide begun on the board before (midnight came mid-slide) doesn't finish on this one.
    @State private var boardCount = 0
    @State private var boardWidth: CGFloat = 402
    /// One change of day by swiping, ever: the days hint has done its job.
    @AppStorage("today.pagedOnce") private var pagedOnce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each later day's pill in the strip, by the day's id, in this view's space.
    @State private var pills: [String: CGRect] = [:]
    /// A bubble sent to another day floating into that day's pill: its friends' photos there wait until it lands.
    @State private var flight: Flight?
    /// Times something landed in each later day's pill, by the day's id: each pops it once.
    @State private var landed: [String: Int] = [:]

    private struct Flight {
        let bubble: Bubble
        let from: SentBubble
        let day: String
        let to: CGPoint
    }

    /// Four or fewer: the board's spots, most important first, each bubble's centre on a 402 × 478 pt board: the first
    /// in the middle (spec F3: "a still cluster with the most important in the middle"; Tim, 2026-12-14: a lone bubble
    /// "should gravitate towards the middle of the screen"), the next two high on the left and right, the fourth below
    /// the middle. The motion prototype's spots (0.5, 0.5), (0.25, 0.18), (0.76, 0.19) and (0.5, 0.84) of the board.
    /// Each bubble is as big as its words, and the physics keeps all of it on the board.
    static let spots: [CGPoint] = [
        CGPoint(x: 201, y: 239), CGPoint(x: 100.5, y: 86), CGPoint(x: 305.5, y: 91), CGPoint(x: 201, y: 401.5),
    ]
    static let board = CGSize(width: 402, height: 478)

    var body: some View {
        let other = selected > 0 && selected <= nextDays.count ? selected - 1 : nil
        let ordered = other.map { nextDays[$0].bubbles } ?? bubbles
        VStack(spacing: 0) {
            TodayHeader(
                date: shown ? ownLine : listLine ?? ownLine,
                title: other.map { Self.shortName(days[$0].name) } ?? "Today", streak: streak,
                stars: max(stars - effects.owed, 0),
                // Stars still flying are held back from the week too, so it counts up as they land.
                week: TodayStore.chipWeek(week, flying: effects.owed).map { ($0, TodayStore.weekLimit) },
                starsLanded: effects.landedAt,
                onMenu: onMenu, onStreak: onStreak, onStars: onStars, streakGlow: streakGlow
            )
            // The small line rolls when it changes with an animation: a tab change. A day swipe changes it with animation
            // off, so it doesn't. Only the line takes this: the title and the chips' numbers keep their own.
            .contentTransition(reduceMotion ? .opacity : .numericText())
            // On the header, not the body's long chain, which the compiler can't check in time with one more.
            .onChange(of: goToDay, initial: true) { _, day in
                guard let day else { return }
                onWentToDay()
                go(to: day)
            }
            // The menu sits where it does on the other tabs' bars.
            .padding(.top, 2)
            // The day being gone to from the moment the change starts, so the strip moves with the board sliding out
            // rather than after it (Tim, 2026-12-22).
            DayStrip(
                todayFaces: todayFaces, done: done, total: total, days: stripDays, selected: going ?? selected,
                onSelect: nextDays.isEmpty ? nil : { go(to: $0) }, landed: landed
            )
            .opacity(holding ? NudgeMotion.Hold.stripDim : 1)
            .allowsHitTesting(!holding)
            GeometryReader { geo in
                // Fits the board to the space left, so shorter phones and larger text shrink it rather than cut it.
                let scale = min(geo.size.width / Self.board.width, geo.size.height / Self.board.height)
                let floating = FloatingBubbles(
                    bubbles: ordered, spots: Self.spots, board: Self.board, scale: scale, area: geo.size,
                    stage: HoldLayout.stage(area: geo.size, below: rowBelow), pips: pips,
                    onOpen: onOpen,
                    // On a later day a promise can be done early or called off; a nudge is only to look at (Tim,
                    // 2026-12-15).
                    onDrop: onDrop, laterDay: other != nil, moment: moment,
                    onMoment: { effects.play($0, at: $1, reduceMotion: reduceMotion) },
                    onOver: {
                        holdOver = $0
                        heldOver = $1
                    },
                    onHolding: { held in
                        withAnimation(NudgeMotion.Hold.stageFade) {
                            holding = held
                            if held {
                                chrome?.staged = true
                                chrome?.trayOpen = false
                            }
                        }
                        if held {
                            onLift()
                            clipBelow = rowBelow
                            boardInFront = true
                        } else {
                            // Held again before it's home: stays in front.
                            withAnimation(NudgeMotion.Hold.clipReturn) {
                                clipBelow = 0
                            } completion: {
                                boardInFront = clipBelow > 0
                                // The row comes back once the bubbles are home, so one let go over its space never
                                // springs back under it; the tabs stay all along (from CodeRabbit).
                                if clipBelow == 0 {
                                    withAnimation(NudgeMotion.Hold.stageFade) { chrome?.staged = false }
                                }
                            }
                        }
                    },
                    hint: hintOn && other == nil ? hintWords : nil,
                    onScroll: {
                        hintOn = false
                        onTouch()
                    },
                    onSwipe: nextDays.isEmpty ? nil : { swiped($0, ended: $1) }, arrivesInPlace: changedDay,
                    // Not today sends a bubble to tomorrow, so from today it floats into tomorrow's pill.
                    sentAway: { other == nil && flies($0) }, onSentAway: { floats($0) })
                floating
                    // A fresh board for each day: a clean swap, no bubble drifting over from the day before.
                    .id([selected, boardCount])
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .simultaneousGesture(TapGesture().onEnded { onTouch() })
                    .overlay {
                        // Another day with nothing on it is a blank board, as in the motion prototype.
                        Group {
                            if ordered.isEmpty && other == nil {
                                AllClearView(
                                    day: day, faces: todayFaces, justCleared: justCleared, answering: clearing,
                                    effects: effects)
                            }
                        }
                        // Only to look at: a swipe over it still changes day.
                        .allowsHitTesting(false)
                    }
                    .offset(x: shift)
                    .overlay(alignment: swipe < 0 ? .trailing : .leading) { cue }
                    // The days hint's companion: until someone has changed day, the next day peeks in at the edge.
                    // It waits a little above the middle, as the cue does, and is gone while a bubble is held (the
                    // prototype's); after the first change of day it slides away.
                    .overlay(alignment: .trailing) {
                        ZStack {
                            if heldOnce && !pagedOnce && selected == 0 && shift == 0 && !holding, let next = days.first
                            {
                                NextDayPeek(name: next.name) { go(to: 1) }
                                    .offset(y: (bottomRoom + NudgeBoard.pillRoom) / 2 - NudgeBoard.peekRise)
                                    // With Reduce Motion it fades only (from CodeRabbit).
                                    .transition(
                                        reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                        // A swipe's first move (not animated itself) still slides it away (from CodeRabbit).
                        .animation(NudgeMotion.settle, value: shift == 0)
                    }
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boardWidth = $0 }
                    // Centred under the strip, over the bubbles (the final frames' toast).
                    .overlay(alignment: .top) {
                        ZStack {
                            if let pill {
                                // A tap on it reaches it with the tray open; not while another tab hides Today.
                                pill.view.toastFrame(
                                    in: chrome, shown: !holding && chrome?.tab == .today, above: NudgeSpace.xs
                                )
                                .padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.xs)
                                .id(pill.kind)
                                // Only the gap under the strip: further up, the board's top edge cuts it off.
                                .transition(
                                    reduceMotion
                                        ? .opacity : .offset(y: -NudgeSpace.s).combined(with: .opacity))
                            }
                        }
                        // Out of the way while a bubble is held, and back as it was (not sliding in again).
                        .opacity(holding ? 0 : 1)
                        .allowsHitTesting(!holding)
                        // Only the pill animates; the bubbles move on their own, frame by frame. It springs in and eases
                        // out (the prototype's).
                        .animation(pill == nil ? NudgeMotion.pillOut : NudgeMotion.pillIn, value: pill?.id)
                    }
                    // While a bubble is held: "Drag onto an action", or "Let go: …", centred just under the day strip
                    // (Tim, 2026-12-13), where the pill above sits otherwise.
                    .overlay(alignment: .top) {
                        if holding {
                            LetGoBanner(
                                over: holdOver, laterDay: other != nil,
                                endsBonus: heldOver.map(bonusOnOffer.contains) ?? false
                            )
                            .padding(.top, NudgeSpace.s)
                            .animation(
                                reduceMotion ? NudgeMotion.Hold.stageFade : NudgeMotion.Hold.bannerSpring,
                                value: holdOver
                            )
                            .allowsHitTesting(false)
                        }
                    }
            }
            // Bubbles never go under the bottom's row; while one is held the stage reaches down over the hidden row, and
            // a bubble let go there springs home over it, not under it.
            .clipShape(BoardClip(below: clipBelow))
            .zIndex(boardInFront ? 1 : 0)
            // Room for the frame's bottom, which floats over this space.
            Color.clear.frame(height: bottomRoom)
        }
        // When Today opens, and each time the app or the tab comes back to it (maybe on a new day): the hint, if one
        // is due; and when an empty board gets its first bubbles (another device added one).
        .task(id: [voiceOver, phase == .active, bubbles.isEmpty, shown]) { await showHint() }
        .coordinateSpace(.named(Self.space))
        // Over the strip and the pill under it, which it passes on its way up.
        .overlay(alignment: .topLeading) {
            if let flight {
                SentFlight(bubble: flight.bubble, from: flight.from, to: flight.to) { land(flight) }
                    .id(flight.from.id)
            }
        }
        // Where each later day's pill is, for a bubble floating into one.
        .backgroundPreferenceValue(StripDayAnchor.self) { anchors in
            GeometryReader { proxy in
                Color.clear.onChange(of: anchors.mapValues { proxy[$0] }, initial: true) { _, frames in
                    pills = frames
                }
            }
        }
        .onChange(of: shown) { _, shown in if !shown { leave() } }
        // The header over the lists says Today's small line while Today shows, to roll from it on a tab change.
        .onChange(of: ownLine, initial: true) { _, line in chrome?.todayLine = line }
        .onChange(of: selected, initial: true) { _, day in
            onDayShown(day > 0 && day <= nextDays.count ? nextDays[day - 1].date : nil)
        }
        .onDisappear { leave() }
        // Undo takes the pill away, or another answer's replaces it: Kept your word's beat still waiting for it doesn't
        // play. (A beat starts a turn after its pill shows, so its own pill never stops it.)
        .onChange(of: pill?.id) { effects.stop() }
        // The total went down (a save refused or undone, or the server earned fewer than the bubble showed): the stars
        // still flying are for nothing, so the header shows the store's total at once.
        .onChange(of: stars) { old, new in if new < old { effects.clear() } }
        // Before the moment plays (a turn later), so the header doesn't count its stars until they land.
        .onChange(of: moment?.id) { if let moment, shown { effects.owe(moment, reduceMotion: reduceMotion) } }
        // Cleared from a card on another tab, the moment doesn't play out of sight (it plays once a day).
        .onChange(of: clears) { if shown { justCleared = true } }
        .onChange(of: bubbles.isEmpty) { _, isEmpty in if !isEmpty { justCleared = false } }
        .onChange(of: undos) {
            justCleared = false
            // The stars went back with Undo: any still flying go too.
            effects.clear()
        }
        // A new board (the day turned over at midnight): its days are different, so start again on today.
        .onChange(of: [day] + nextDays.map(\.date)) {
            boardCount += 1
            going = nil
            // The old board (and any swipe or hold on it) is gone: nothing is held.
            holding = false
            chrome?.staged = false
            holdOver = nil
            clipBelow = 0
            boardInFront = false
            selected = 0
            shift = 0
            swipe = 0
            armed = false
        }
        // Over everything, so the stars can fly from the board up to the header's stars chip.
        .overlayPreferenceValue(StarsChipAnchor.self) { chip in
            GeometryReader { proxy in
                // On the chip's star itself, at its left, not the chip's middle (the prototype's).
                DoneEffectsLayer(
                    effects: effects,
                    target: chip.map {
                        CGPoint(x: proxy[$0].minX + NudgeCount.chipSide + NudgeCount.chipStar / 2, y: proxy[$0].midY)
                    })
            }
        }
        .nudgeSky()
    }

    /// The strip's days, with the friends of a bubble still floating into one left out of its pill until it lands.
    private var stripDays: [StripDay] {
        guard let flight else { return days }
        let names = flight.bubble.people.map(\.name)
        return days.map { day in
            day.id == flight.day
                ? StripDay(id: day.id, name: day.name, faces: Self.faces(day.faces, without: names)) : day
        }
    }

    /// `faces` less one bubble for each friend named: a friend with one fewer, or gone when it was their only one.
    static func faces(_ faces: [StripFace], without names: [String]) -> [StripFace] {
        faces.compactMap { face in
            guard names.contains(face.name) else { return face }
            return face.count > 1
                ? StripFace(name: face.name, photo: face.photo, count: face.count - 1, left: face.left) : nil
        }
    }

    /// Bubble `id` is leaving Today for tomorrow (Not today), and can float into tomorrow's pill: not with Reduce Motion,
    /// nor before the pill or the bubble on tomorrow is known. Otherwise it leaves as an answered one does, and the
    /// pill has its friends at once.
    private func flies(_ id: String) -> Bool {
        guard !reduceMotion, sentAway(id), let day = days.first?.id, pills[day] != nil else { return false }
        return nextDays.first { $0.date == day }?.bubbles.contains { $0.id == id } == true
    }

    /// A bubble left the board for tomorrow (Not today): it floats into tomorrow's pill.
    private func floats(_ sent: SentBubble) {
        guard let day = days.first?.id, let pill = pills[day],
            let bubble = nextDays.first(where: { $0.date == day })?.bubbles.first(where: { $0.id == sent.id })
        else { return }
        flight = Flight(bubble: bubble, from: sent, day: day, to: CGPoint(x: pill.midX, y: pill.midY))
    }

    /// The bubble is in its pill: the pill gains its friends and pops once.
    private func land(_ arrived: Flight) {
        guard flight?.from.id == arrived.from.id else { return }
        withAnimation(NudgeMotion.land) {
            flight = nil
            landed[arrived.day, default: 0] += 1
        }
    }

    /// The room under the board for the frame's bottom (the action bar, the reminders button and the tabs).
    private var bottomRoom: CGFloat { (chrome?.bottomHeight ?? NudgeChrome.bottomHeight) + NudgeSpace.s }

    /// What the hold stage takes below the board: the bottom's row (the action bar and the reminders button) and the gap
    /// above it, down to the tabs.
    private var rowBelow: CGFloat { NudgeSpace.s + (chrome?.rowHeight ?? NudgeChrome.rowHeight) + NudgeChrome.gap }

    /// The one-time hint's words, until it has done its job: until the first hold-and-drop, "Hold a bubble…" while
    /// there's a bubble to hold; then, until the first change of day, "Swipe sideways…". After a change of day, none
    /// (spec F3).
    private var hintWords: (systemImage: String, text: String)? {
        BottomLine.hint(
            heldOnce: heldOnce, pagedOnce: pagedOnce, bubbles: !bubbles.isEmpty, otherDays: !nextDays.isEmpty)?.words
    }

    /// When Today opens, at most once a day and until it has done its job, the hint holds the line under the bubbles
    /// for `NudgeMotion.hintStays`, then fades (spec F3). With VoiceOver the bubbles name their actions instead, so no
    /// timed hint shows.
    private func showHint() async {
        let now = Date.now
        guard shown, phase == .active, hintWords != nil, !voiceOver,
            BottomLine.hintDue(lastShown: Date(timeIntervalSince1970: hintShownAt), now: now)
        else { return }
        hintShownAt = now.timeIntervalSince1970
        hintOn = true
        try? await Task.sleep(for: NudgeMotion.hintStays)
        hintOn = false
    }

    /// Another tab took Today's place, or Today closed.
    private func leave() {
        effects.clear()
        // Gone mid-hold (the board failed, or a second finger took another tab): the row comes back.
        chrome?.staged = false
        // An all-clear cut short by leaving Today doesn't start again on coming back: only a new clear plays it.
        justCleared = false
    }

    /// While swiping: the day the swipe goes to waits at the screen's edge, a little above the middle of the space under
    /// the strip (the board and the frame's bottom below it), and goes solid once past the line. The prototype's
    /// `pageCue`: it fades in over the swipe up to the line.
    @ViewBuilder private var cue: some View {
        let paging = DayPaging(day: selected, days: nextDays.count + 1)
        if let to = paging.cue(swipe) {
            let progress = min(1, abs(swipe) / DayPaging.distance)
            DayCue(name: to == 0 ? "Today" : days[to - 1].name, forward: swipe < 0, armed: armed)
                .opacity(progress)
                .padding(.horizontal, NudgeBoard.cueEdge)
                .offset(y: (bottomRoom + NudgeBoard.pillRoom) / 2 - NudgeBoard.cueRise)
        }
    }

    /// A sideways swipe on the board (spec Q25): the board follows heavily, clicks as it crosses the line, and on
    /// letting go changes day only past it.
    private func swiped(_ width: CGFloat, ended: Bool) {
        guard going == nil else { return }
        let paging = DayPaging(day: selected, days: nextDays.count + 1)
        if ended {
            let to = paging.landing(width)
            if to != selected {
                go(to: to)
            } else {
                withAnimation(Self.snapBack) { shift = 0 }
                swipe = 0
                armed = false
            }
            return
        }
        // A new swipe: the haptics get ready for its click at the line.
        if swipe == 0 { DoneHaptics.shared.prepare() }
        shift = paging.shift(width)
        swipe = width
        if paging.armed(width) != armed {
            armed.toggle()
            // Past the line a crisp click; turned back before it, a much lighter tick (the prototype's).
            if armed {
                DoneHaptics.shared.play(.click)
                lastClick = .now
            } else {
                DoneHaptics.shared.play(.tick)
            }
        }
    }

    /// A swipe let go before the line: the board springs back (the prototype's).
    private static let snapBack = Animation.spring(response: 0.35, dampingFraction: 0.82)

    /// Changes day: the board slides out the way it's going, the new day's bubbles come in already in place from the
    /// other side (the prototype's `goToDay`).
    private func go(to day: Int) {
        // Never while a bubble is held (a second finger on the peek): the hold ends with its own board.
        guard going == nil, !holding, day != selected, (0...nextDays.count).contains(day) else { return }
        let forward = day > selected
        // The peek slides away with the first change of day.
        withAnimation(.easeInOut(duration: 0.35)) { pagedOnce = true }
        // The day changing clicks as it starts, unless a swipe clicked crossing the line just now (the prototype's 0.35 s).
        if Date.now.timeIntervalSince(lastClick) > 0.35 { DoneHaptics.shared.play(.click) }
        swipe = 0
        armed = false
        // The reminders tray is today's: it closes as the day changes (the prototype's).
        chrome?.trayOpen = false
        if reduceMotion {
            changedDay = true
            selected = day
            shift = 0
            return
        }
        going = day
        let board = boardCount
        withAnimation(.easeIn(duration: 0.14)) { shift = forward ? -boardWidth : boardWidth }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            // Midnight's new board came mid-slide: it already cleared `going` and stays on today.
            guard boardCount == board else { return }
            // A bubble was picked up during the slide: it stays on its own board, so the day doesn't change under it.
            guard !holding else {
                withAnimation(Self.snapBack) { shift = 0 }
                going = nil
                return
            }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                changedDay = true
                selected = day
                shift = (forward ? boardWidth : -boardWidth) / 2
            }
            // Other taps and swipes wait until the new board has finished sliding in.
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                shift = 0
            } completion: {
                if boardCount == board { going = nil }
            }
        }
    }

    /// Today's own small line: the date of the day showing, short while the stars chip shows the week.
    private var ownLine: String {
        let weekShown = TodayStore.chipWeek(week, flying: effects.owed) != nil
        return Self.dateLine(for: selected, today: date, nextDays: nextDays.map(\.date), short: weekShown ? day : nil)
    }

    /// The small line over the title: the date alone on every day, "Tue, Dec 15" (the header shows it in capitals), as on
    /// Today. A suffix ("· Planned") cut it off next to the chips, and the title and the strip already say which day it
    /// is (Tim, 2026-12-14). `today` is Today's own line; `nextDays` the next days' dates ("2026-12-15"). `short` is
    /// today's date ("2026-12-15") while the stars chip shows the week: then the line is the weekday and day alone
    /// ("Tue 15"), so it never runs into the wider chip (Tim, 2026-12-15).
    static func dateLine(for selected: Int, today: String, nextDays: [String], short: String? = nil) -> String {
        let other = selected > 0 && selected <= nextDays.count ? nextDays[selected - 1] : nil
        // No closures here: the tests call this off the main actor, and a closure in a view would be held to it.
        if let short { return headerDate(other ?? short, short: true) }
        if let other { return headerDate(other) }
        return today
    }

    /// A strip day's short name for the title: "Sun 29" → "Sun".
    static func shortName(_ name: String) -> String { String(name.split(separator: " ").first ?? Substring(name)) }
}

/// The board's own space, and `below` points more under it: the hold stage's, while a bubble is held.
private struct BoardClip: Shape {
    var below: CGFloat

    /// So the edge moves back up gradually (`clipReturn`), not cutting a bubble still springing home.
    var animatableData: CGFloat {
        get { below }
        set { below = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Room above the top and below the bottom for glows and shadows, which a hard edge would cut into a straight
        // line (Tim, 2026-12-22). The floor keeps the bubbles themselves off the row and the tray.
        Path(
            CGRect(
                x: rect.minX, y: rect.minY - NudgeBoard.topBleed, width: rect.width,
                height: rect.height + NudgeBoard.topBleed + max(below, NudgeBoard.shadowBleed)))
    }
}

#if DEBUG
    /// The sample Today (or the empty one) in the app's frame, as `HomeView` shows it: the bottom, the tray, the drawer.
    struct SampleToday: View {
        let empty: Bool
        @State private var chrome = ChromeState()
        /// Bubbles dropped on an action that answers them: they leave, as on the real board.
        @State private var answered: Set<String> = []
        /// Done ones play the done moment and add their stars, so the count can be seen rolling up.
        @State private var earned = 0
        /// Done ones join today's count as done, a later day's too (spec F4: "1 of 7" becomes "2 of 8").
        @State private var doneMore = 0
        @State private var laterDone = 0
        @State private var moment: TodayStore.Moment?

        var body: some View {
            Group {
                if empty {
                    EmptyTodayView(onMenu: openDrawer)
                } else {
                    today
                }
            }
            .appFrame(
                chrome: chrome, speaking: nil, remindersLeft: 0,
                tray: AnyView(ReminderTray(count: 0, add: {}, onClose: { chrome.trayOpen = false }) { EmptyView() }),
                onPromise: {}, onSend: { _ in }, onSoon: { _ in },
                drawer: { Drawer(name: "You", initials: nil, streak: 41, stars: 45) { chrome.drawerOpen = false } })
        }

        private var today: TodayView {
            var today = TodayView.sample
            // -bubbles N: only the first N, to look at a cluster of four or fewer.
            if let at = CommandLine.arguments.firstIndex(of: "-bubbles"), at + 1 < CommandLine.arguments.count,
                let count = Int(CommandLine.arguments[at + 1])
            {
                today.bubbles = Array(today.bubbles.prefix(count))
            }
            let later = Set(today.nextDays.flatMap { $0.bubbles.map(\.id) })
            let stars = Dictionary(
                (today.bubbles + today.nextDays.flatMap(\.bubbles)).map { ($0.id, $0.stars) },
                uniquingKeysWith: { a, _ in a })
            today.bubbles.removeAll { answered.contains($0.id) }
            today.nextDays = today.nextDays.map { ($0.date, $0.bubbles.filter { !answered.contains($0.id) }) }
            today.stars += earned
            today.done += doneMore
            today.total += laterDone
            today.moment = moment
            today.onDrop = { id, action in
                if action.leavesTheBoard { answered.insert(id) }
                if action.role == .done, let won = stars[id] {
                    earned += won
                    doneMore += 1
                    if later.contains(id) { laterDone += 1 }
                    moment = TodayStore.Moment(bubbleId: id, kind: .done(stars: won), counted: true)
                }
            }
            today.onMenu = openDrawer
            return today
        }

        private func openDrawer() {
            withAnimation(NudgeMotion.chrome(reduceMotion: false)) { chrome.drawerOpen = true }
        }
    }

    /// Sample bubbles for looking at Today before F3 has real data (debug builds only, launch argument -today).
    extension TodayView {
        static var sample: TodayView {
            // In the server's order: promises, the birthday, the rhythm nudge that's due, then Nudge's other nudges.
            // Stars at the doubled values (specs/005-promises, decision 18): Text 10, Call and Play 40.
            var sample = TodayView(
                date: "Tue, Nov 24",
                bubbles: [
                    Bubble(
                        id: "basketball", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", stars: 40,
                        people: [.init(name: "Sam"), .init(name: "Priya Shah")], reminds: true),
                    Bubble(
                        id: "run", kind: .promise, eyebrow: "Promise", title: "Go for a run", stars: 40,
                        person: .init(name: "Noah")),
                    Bubble(
                        id: "birthday", kind: .birthday, eyebrow: "Birthday · today", title: "Wish a happy birthday",
                        stars: 10, person: .init(name: "Mom")),
                    Bubble(
                        id: "job", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask about his new job",
                        subline: "This, or any catch-up by Fri", stars: 40, person: .init(name: "Leo")),
                    Bubble(
                        id: "offer", kind: .justInTime, eyebrow: "Nudge · today only", title: "Ask how the offer went",
                        stars: 10, person: .init(name: "Priya Shah")),
                    Bubble(
                        id: "photos", kind: .justInTime, eyebrow: "Nudge", title: "Send the game photos", stars: 10,
                        person: .init(name: "Sam")),
                ],
                // Noah's bubble was done this morning: his photo is lit; the rest wait.
                todayFaces: [
                    StripFace(name: "Sam", count: 2, left: 2), StripFace(name: "Mom", left: 1),
                    StripFace(name: "Leo", left: 1), StripFace(name: "Priya Shah", count: 2, left: 2),
                    StripFace(name: "Noah"),
                ],
                streak: 41, stars: 45, done: 1, total: 7,
                days: [
                    StripDay(id: "wed", name: "Wed", faces: [StripFace(name: "Sam")]),
                    StripDay(id: "thu", name: "Thu", faces: [StripFace(name: "Priya Shah"), StripFace(name: "Mom")]),
                    StripDay(
                        id: "fri", name: "Fri",
                        faces: [StripFace(name: "Noah"), StripFace(name: "Leo"), StripFace(name: "Sam")]),
                    StripDay(id: "sat", name: "Sat", faces: []),
                ],
                nextDays: [
                    (
                        "2026-11-25",
                        [
                            Bubble(
                                id: "jersey", kind: .promise, eyebrow: "Promise · Wed",
                                title: "Give Sam his jersey back",
                                stars: 20, person: .init(name: "Sam"))
                        ]
                    ),
                    (
                        "2026-11-26",
                        [
                            Bubble(
                                id: "dinner", kind: .promise, eyebrow: "Promise · Thu 7 PM", title: "Dinner with Mom",
                                stars: 40, person: .init(name: "Mom")),
                            Bubble(
                                id: "interview", kind: .justInTime, eyebrow: "Nudge · Thu",
                                title: "Wish Priya luck for her interview", stars: 10, person: .init(name: "Priya Shah")
                            ),
                        ]
                    ),
                    (
                        "2026-11-27",
                        [
                            Bubble(
                                id: "couch", kind: .promise, eyebrow: "Promise · Fri",
                                title: "Help Noah move his couch",
                                stars: 40, person: .init(name: "Noah")),
                            Bubble(
                                id: "leo", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Call Leo", stars: 40,
                                person: .init(name: "Leo")),
                        ]
                    ),
                    // A day with nothing on it yet: only the board changes, never the header or the strip.
                    ("2026-11-28", []),
                ],
                // A bubble can be held and dragged here, to look at the hold stage; a drop saves nothing.
                onDrop: { _, _ in })
            sample.pips = ["basketball": 3, "birthday": 5, "job": 3, "offer": 2, "photos": 3]
            return sample
        }
    }

    #Preview("Today, sample") { TodayView.sample }
#endif

import NudgeUI
import SwiftUI

/// Today (spec F3): the header, the day strip and the bubbles scattered across the board, above the app frame's bottom
/// (spec 009: the action bar, the reminders button and the tabs, drawn by `HomeView`). Bubbles come in the server's order (what it costs to leave them): four or fewer sit in a cluster,
/// the first in its middle; more than fit scroll sideways, the next one peeking in off the right edge.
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
    /// Promises still being saved, by id: there's no card yet, so they don't lift or open.
    var stillPromising: Set<String> = []
    /// The promises whose calling off on their day puts out the flame.
    var flameAtStake: Set<String> = []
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
    /// The faces of the friends that moment was done with, who light up as it plays.
    var momentPeople: [Bubble.Person] = []
    /// Today's date, "2026-12-08": the all-clear moment plays once for it.
    var day = ""
    /// The one-time hints show; not in the tour, where Nudge says it.
    var hints = true
    /// Times an answer given here took the last open bubble off Today (`TodayStore.clears`): only these play the
    /// all-clear moment, not a board read again with nothing left (a new day, another phone).
    var clears = 0
    /// The answer that cleared Today is still on its way (`TodayStore.clearing`).
    var clearing = false
    /// Something is over Today (a sheet, the check-in, the chat, a full screen of the flame's): the all-clear moment waits.
    var covered = false
    /// A sheet is over Today: the done moment waits until it has slid away.
    var sheetOpen = false
    /// The all-clear moment started or ended: the flame rolls up after it.
    var onClearPlaying: (Bool) -> Void = { _ in }
    /// Told when a sheet covers Today, and again once it has slid away.
    var onBehindSheet: (Bool) -> Void = { _ in }
    /// Undos tapped (`TodayStore.undos`): the last bubble is on its way back, so the day isn't clear after all.
    var undos = 0
    /// This week's stars and the most a week pays, for the header's pill near the limit ("370 / 400"); nil when not
    /// known.
    var week: Int?
    var weekLimit: Int?
    /// How the flame is doing; nil shows it as before the server sent it.
    var flame: FlameState?
    /// How long it has been paused, which draws it lower.
    var daysLate = 1
    /// On the last day to save the flame, what is enough ("A call or a text to Leo is enough."); nil otherwise.
    var lastDay: String?
    /// Tapping the pill: the streak and stars page.
    var onStreak: (StreakStarsSide) -> Void = { _ in }
    /// The flame and its number glow while it goes up (`FlameMoment`).
    var streakGlow = false
    /// Whether a bubble was sent to another day, by its id (`TodayStore.isSentAway`): it floats into
    /// tomorrow's pill as it leaves (`flies`).
    var sentAway: (String) -> Bool = { _ in false }

    /// Today's own space: where the done moment's stars burst and fly.
    static let space = "today"
    @State private var effects = DoneEffects()
    /// The last open bubble was answered just now, with Today showing (not opened already clear).
    @State private var justCleared = false
    /// The all-clear moment is on the screen.
    @State private var clearPlaying = false
    /// A bubble is held (spec F6): the strip dims, and the bottom's row (the action bar and the reminders button) gives
    /// its space to the hold stage.
    @State private var holding = false
    @Environment(LastUpdated.self) private var lastUpdated: LastUpdated?
    /// The line under the title. It waits while a bubble is held, so nothing moves under your finger.
    @State private var offline: String?
    /// The live action the held bubble is over: its words show at the top of the screen.
    @State private var holdOver: HoldAction?
    /// The bubble that's over it.
    @State private var heldOver: String?
    /// The app's frame (absent in the sample): told when a bubble is held, so its row steps aside.
    @Environment(ChromeState.self) private var chrome: ChromeState?
    @Environment(\.crisisShown) private var crisisShown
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
    @State private var lastDayHeight: CGFloat = 0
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

    /// A cluster: the arrangement, most important first, each bubble's centre on a 402 × 478 pt board: the first in
    /// the middle, the next two high on the left and right, the fourth below the middle. The motion prototype's spots
    /// (0.5, 0.5), (0.25, 0.18), (0.76, 0.19) and (0.5, 0.84) of the board. Each bubble is as big as its words, and the
    /// physics moves the whole group to the middle of the clear space.
    static let spots: [CGPoint] = [
        CGPoint(x: 201, y: 239), CGPoint(x: 100.5, y: 86), CGPoint(x: 305.5, y: 91), CGPoint(x: 201, y: 401.5),
    ]
    static let board = CGSize(width: 402, height: 478)

    var body: some View {
        let other = selected > 0 && selected <= nextDays.count ? selected - 1 : nil
        let ordered = effects.drawing(
            other.map { nextDays[$0].bubbles } ?? bubbles, on: other.map { nextDays[$0].date } ?? day, moment: moment)
        VStack(spacing: 0) {
            TodayHeader(
                title: name.title, spokenTitle: name.spoken, streak: streak,
                stars: max(stars - effects.owed, 0),
                // Stars still flying are held back from the week too, so it counts up as they land.
                week: TodayStore.chipWeek(week, limit: weekLimit, flying: effects.owed),
                starsLanded: effects.landedAt,
                onMenu: onMenu, onStreak: onStreak, streakGlow: streakGlow, flame: flame,
                daysLate: daysLate
            )
            // On the header, not the body's long chain, which the compiler can't check in time with one more.
            .onChange(of: goToDay, initial: true) { _, day in
                guard let day else { return }
                onWentToDay()
                go(to: day)
            }
            // The menu sits where it does on the other tabs' bars.
            .padding(.top, 2)
            .nudgeFadesUnderGlass()
            OfflineLine(offline, onSoftPage: false)
                .opacity(holding ? NudgeMotion.Hold.stripDim : 1)
                .nudgeFadesUnderGlass()
                .onChange(of: holding ? offline : lastUpdated?.line(for: .today), initial: true) { offline = $1 }
            // The day being gone to from the moment the change starts, so the strip moves with the board sliding out
            // rather than after it (Tim, 2026-12-22).
            DayStrip(
                date: date, todayFaces: todayFaces, done: done, total: total, days: stripDays,
                selected: going ?? selected,
                onSelect: nextDays.isEmpty ? nil : { go(to: $0) }, landed: landed
            )
            .opacity(holding ? NudgeMotion.Hold.stripDim : 1)
            .nudgeFadesUnderGlass()
            .allowsHitTesting(!holding)
            GeometryReader { geo in
                // Fits the board to the space left, so shorter phones and larger text shrink it rather than cut it.
                let scale = min(geo.size.width / Self.board.width, geo.size.height / Self.board.height)
                let floating = FloatingBubbles(
                    bubbles: ordered, spots: Self.spots, board: Self.board, scale: scale, area: geo.size,
                    origin: geo.frame(in: .named(Self.space)).origin,
                    stage: HoldLayout.stage(area: geo.size, below: rowBelow),
                    onOpen: onOpen,
                    // On a later day a promise can be done early or called off; a nudge is only to look at (Tim,
                    // 2026-12-15).
                    onDrop: onDrop, laterDay: other != nil, stillPromising: stillPromising, moment: moment,
                    onMoment: { effects.play($0, with: momentPeople, at: $1(), reduceMotion: reduceMotion) },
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
                    },
                    onSwipe: nextDays.isEmpty ? nil : { swiped($0, ended: $1) }, arrivesInPlace: changedDay,
                    // A bubble sent to tomorrow floats from today into tomorrow's pill.
                    sentAway: { other == nil && flies($0) }, onSentAway: { floats($0) })
                floating
                    // A fresh board for each day: a clean swap, no bubble drifting over from the day before.
                    .id([selected, boardCount])
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .overlay {
                        // Another day with nothing on it is a blank board, as in the motion prototype.
                        Group {
                            if other == nil && (ordered.isEmpty || justCleared) {
                                // It waits for a bubble in hand to be let go.
                                AllClearView(
                                    day: day, justCleared: justCleared,
                                    answering: clearing || holding, covered: covered || effects.behindSheet,
                                    bubblesLeft: !ordered.isEmpty, playing: $clearPlaying, effects: effects)
                            }
                        }
                        .nudgeFadesUnderGlass()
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
                        .nudgeFadesUnderGlass()
                    }
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boardWidth = $0 }
                    // Centred under the strip, over the bubbles (the final frames' toast).
                    .overlay(alignment: .top) {
                        ZStack {
                            if let pill {
                                // A tap on it reaches it with the tray open; not while another tab hides Today.
                                pill.view.toastFrame(
                                    in: chrome, shown: !holding && chrome?.tab == .today, above: NudgeSpace.xs,
                                    overTray: pill.kind == "message"
                                )
                                .frame(maxWidth: .infinity)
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
                        .nudgeFadesUnderGlass()
                    }
                    .overlay(alignment: .top) {
                        PillPlace(chrome: chrome).padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.xs)
                    }
                    // While a bubble is held: "Drag onto an action", or "Let go: …", centred just under the day strip
                    // (Tim, 2026-12-13), where the pill above sits otherwise.
                    .overlay(alignment: .top) {
                        if holding {
                            LetGoBanner(
                                over: holdOver, laterDay: other != nil,
                                flameAtStake: heldOver.map(flameAtStake.contains) ?? false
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
            if let lastDay, other == nil {
                LastDayCard("Today is the last day to save your flame.", words: lastDay)
                    .padding(.horizontal, NudgeChrome.side)
                    .padding(.top, NudgeSpace.s)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { lastDayHeight = $0 }
                    // A held bubble has the space down to the tabs.
                    .opacity(holding ? 0 : 1)
                    .nudgeFadesUnderGlass()
            }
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
        // Tells the frame which day shows.
        .onChange(of: selected, initial: true) { _, day in
            onDayShown(day > 0 && day <= nextDays.count ? nextDays[day - 1].date : nil)
            // Another day opened under the all-clear moment (a notification tapped): the moment goes.
            if day > 0 { clearPlaying = false }
        }
        // The all-clear moment's own full screen, or the flame's, covers Today without leaving it.
        .onDisappear { if !clearPlaying && !covered { leave() } }
        .onChange(of: sheetOpen, initial: true) { effects.sheet(open: sheetOpen) }
        // Undo takes the pill away, or another answer's replaces it: Kept your word's beat still waiting for it doesn't
        // play. (A beat starts a turn after its pill shows, so its own pill never stops it.)
        .onChange(of: pill?.id) { effects.stop() }
        // The total went down: a save refused or undone, or the server earned fewer than the bubble showed.
        .onChange(of: stars) { old, new in if new < old { effects.fell(by: old - new) } }
        // Before the moment plays (a turn later), so the header doesn't count its stars until they land.
        .onChange(of: moment?.id) { if let moment, shown { effects.owe(moment, reduceMotion: reduceMotion) } }
        // Cleared from a card on another tab, the moment doesn't play out of sight (it plays once a day).
        .onChange(of: clears) { if shown { justCleared = true } }
        .onChange(of: bubbles.map(\.id)) { old, new in
            if Self.cameBack(old, new) { notClear() }
            effects.cameBack(Set(new).subtracting(old))
        }
        .onChange(of: clearPlaying) { onClearPlaying(clearPlaying) }
        .onChange(of: crisisShown) { if crisisShown { FlameMoment.still { clearPlaying = false } } }
        .onChange(of: undos) {
            notClear()
            // The stars went back with Undo: any still flying go too.
            effects.clear()
        }
        // A new board (the day ended at 3 AM): its days are different, so start again on today.
        .onChange(of: [day] + nextDays.map(\.date)) {
            boardCount += 1
            notClear()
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
        // Over everything, so the stars can fly from the board up to the star in the header's pill.
        .overlayPreferenceValue(StarAnchor.self) { star in
            GeometryReader { proxy in
                DoneEffectsLayer(
                    effects: effects, target: star.map { CGPoint(x: proxy[$0].midX, y: proxy[$0].midY) }
                )
                .onChange(of: effects.behindSheet, initial: true) { onBehindSheet(effects.behindSheet) }
            }
        }
        .nudgeSky()
    }

    /// A bubble is on Today that wasn't: an answer that didn't save, or a new one. Either way the day isn't just cleared.
    static func cameBack(_ old: [String], _ new: [String]) -> Bool { !Set(new).isSubset(of: old) }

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

    /// Bubble `id` is leaving Today for tomorrow, and can float into tomorrow's pill: not with Reduce Motion,
    /// nor before the pill or the bubble on tomorrow is known. Otherwise it leaves as an answered one does, and the
    /// pill has its friends at once.
    private func flies(_ id: String) -> Bool {
        guard !reduceMotion, sentAway(id), let day = days.first?.id, pills[day] != nil else { return false }
        return nextDays.first { $0.date == day }?.bubbles.contains { $0.id == id } == true
    }

    /// A bubble left the board for tomorrow: it floats into tomorrow's pill.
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

    /// What the hold stage takes below the board: the last day's card, the bottom's row (the action bar and the
    /// reminders button) and the gap above it, down to the tabs.
    private var rowBelow: CGFloat {
        NudgeSpace.s + (chrome?.rowHeight ?? NudgeChrome.rowHeight) + NudgeChrome.gap
            + (lastDay != nil && selected == 0 ? lastDayHeight : 0)
    }

    /// The one-time hint's words, until it has done its job: until the first hold-and-drop, "Hold a bubble…" while
    /// there's a bubble to hold; then, until the first change of day, "Swipe sideways…". After a change of day, none
    /// (spec F3).
    private var hintWords: (systemImage: String, text: String)? {
        BottomLine.hint(
            heldOnce: heldOnce, pagedOnce: pagedOnce, bubbles: bubbles.contains { !$0.asking },
            otherDays: !nextDays.isEmpty)?.words
    }

    /// When Today opens, at most once a day and until it has done its job, the hint holds the line under the bubbles
    /// for `NudgeMotion.hintStays`, then fades (spec F3). With VoiceOver the bubbles name their actions instead, so no
    /// timed hint shows.
    private func showHint() async {
        let now = Date.now
        guard hints, shown, phase == .active, hintWords != nil, !voiceOver,
            BottomLine.hintDue(lastShown: Date(timeIntervalSince1970: hintShownAt), now: now)
        else { return }
        hintShownAt = now.timeIntervalSince1970
        hintOn = true
        try? await Task.sleep(for: NudgeMotion.hintStays)
        hintOn = false
    }

    /// Something is left on today after all: the all-clear moment doesn't play, or goes.
    private func notClear() {
        justCleared = false
        clearPlaying = false
    }

    /// Another tab took Today's place, or Today closed.
    private func leave() {
        effects.clear()
        // Gone mid-hold (the board failed, or a second finger took another tab): the row comes back.
        chrome?.staged = false
        // An all-clear cut short by leaving Today doesn't start again on coming back: only a new clear plays it.
        notClear()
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

    /// The day's name in the bar. It changes as the board starts sliding out, together with the strip.
    private var name: (title: String, spoken: String) {
        Self.dayName(for: going ?? selected, nextDays: nextDays.map(\.date))
    }

    /// "Today", or another day's date: "Nov 25", since the strip under it says the weekday, and for VoiceOver
    /// "Wednesday, November 25" (Tim, 2026-12-23). `nextDays` are dates ("2026-11-25").
    static func dayName(for selected: Int, nextDays: [String]) -> (title: String, spoken: String) {
        guard selected > 0, selected <= nextDays.count else { return ("Today", "Today") }
        let day = nextDays[selected - 1]
        return (
            LocalDay.words(day, .dateTime.month(.abbreviated).day()),
            LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day())
        )
    }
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
            // -long: names, titles and Nudge's words at their longest, to look at bubbles that don't fit together.
            if CommandLine.arguments.contains("-long") { today.bubbles = TodayView.longest }
            // -due: six friends due, so six "Catch up" bubbles.
            if CommandLine.arguments.contains("-due") { today.bubbles = TodayView.allDue }
            // -bubbles N: only the first N, to look at a cluster of four or fewer.
            if let at = CommandLine.arguments.firstIndex(of: "-bubbles"), at + 1 < CommandLine.arguments.count,
                let count = Int(CommandLine.arguments[at + 1])
            {
                today.bubbles = Array(today.bubbles.prefix(count))
            }
            let later = Set(today.nextDays.flatMap { $0.bubbles.map(\.id) })
            let kinds = Dictionary(
                (today.bubbles + today.nextDays.flatMap(\.bubbles)).map { ($0.id, $0.kind) },
                uniquingKeysWith: { a, _ in a })
            let stars = Dictionary(
                (today.bubbles + today.nextDays.flatMap(\.bubbles)).map { ($0.id, $0.stars) },
                uniquingKeysWith: { a, _ in a })
            today.momentPeople =
                (today.bubbles + today.nextDays.flatMap(\.bubbles)).first { $0.id == moment?.bubbleId }?.people ?? []
            today.bubbles.removeAll { answered.contains($0.id) }
            today.nextDays = today.nextDays.map { ($0.date, $0.bubbles.filter { !answered.contains($0.id) }) }
            today.stars += earned
            today.done += doneMore
            today.total += laterDone
            today.moment = moment
            today.onDrop = { id, action in
                if let kind = kinds[id], action.leavesTheBoard(kind) { answered.insert(id) }
                if action.role == .done, let won = stars[id] {
                    earned += won
                    doneMore += 1
                    // A later day's, or Nudge's optional one, joins today's count once it's done.
                    if later.contains(id) || kinds[id] == .justInTime { laterDone += 1 }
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
        static var longest: [Bubble] {
            var late = Bubble(
                id: "late", kind: .rhythm, eyebrow: "", title: "Catch up",
                subline: "Ask how the thesis defense went last Fri", stars: 40,
                person: .init(name: "Christopher-James"))
            late.label = "12 days late"
            late.starsUpTo = true
            late.nudgeSays = true
            return [
                late,
                Bubble(
                    id: "couch", kind: .promise, eyebrow: "Promise · Today, 11:30 AM",
                    title: "Help carry the couch up to the apartment", stars: 50,
                    people: [.init(name: "Alexandria-Rose"), .init(name: "Sam"), .init(name: "Leo")]),
                Bubble(
                    id: "photos", kind: .justInTime, eyebrow: "Nudge",
                    title: "Send the photos from the birthday dinner",
                    stars: 10, person: .init(name: "Bartholomew-Lee")),
            ]
        }

        static var allDue: [Bubble] {
            [
                ("Leo", "Ask how the first week at the new job went", "3 days late"),
                ("Mom", "Ask how the garden is doing", "1 day late"),
                ("Sam", "Ask how the half marathon training is going", "Due today"),
                ("Priya", "Ask how the interview went", "Due today"),
                ("Noah", "Ask if the new flat feels like home yet", "Due today"),
                ("June", "Ask about the trip to Lisbon", "Due today"),
            ].map { name, ask, due in
                var bubble = Bubble(
                    id: "due-\(name)", kind: .rhythm, eyebrow: "", title: "Catch up", subline: ask, stars: 40,
                    person: .init(name: name))
                bubble.label = due
                bubble.starsUpTo = true
                bubble.nudgeSays = true
                return bubble
            }
        }

        static var sample: TodayView {
            // In the server's order: promises, the birthday, the friend who's due, then Nudge's nudges.
            var leo = Bubble(
                id: "job", kind: .rhythm, eyebrow: "", title: "Catch up",
                subline: "Ask about the new job", stars: 40, person: .init(name: "Leo"))
            leo.label = "Due today"
            leo.starsUpTo = true
            leo.nudgeSays = true
            let sample = TodayView(
                date: "Tue, Nov 24",
                bubbles: [
                    Bubble(
                        id: "basketball", kind: .promise, eyebrow: "Promise · Today, 6 PM", title: "Basketball",
                        stars: 40,
                        people: [.init(name: "Sam"), .init(name: "Priya Shah")], reminds: true),
                    Bubble(
                        id: "run", kind: .promise, eyebrow: "Promise · Today", title: "Go for a run", stars: 20,
                        person: .init(name: "Noah")),
                    Bubble(
                        id: "birthday", kind: .birthday, eyebrow: "Birthday · today", title: "Wish a happy birthday",
                        stars: 10, person: .init(name: "Mom")),
                    leo,
                    Bubble(
                        id: "offer", kind: .justInTime, eyebrow: "Nudge · today only", title: "Ask how the offer went",
                        stars: 10, person: .init(name: "Priya Shah")),
                    Bubble(
                        id: "photos", kind: .justInTime, eyebrow: "Nudge", title: "Send the game photos", stars: 10,
                        person: .init(name: "Sam")),
                ],
                // Noah's bubble was done this morning: his photo is lit; the rest wait.
                todayFaces: [
                    StripFace(name: "Sam", count: 2, left: 1), StripFace(name: "Mom", left: 1),
                    StripFace(name: "Leo", left: 1), StripFace(name: "Priya Shah", count: 2, left: 1),
                    StripFace(name: "Noah"),
                ],
                streak: 41, stars: 45, done: 1, total: 5,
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
                                stars: 40, person: .init(name: "Sam"))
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
                                stars: 40, person: .init(name: "Noah"))
                        ]
                    ),
                    // A day with nothing on it yet: only the board changes, never the header or the strip.
                    ("2026-11-28", []),
                ],
                // A bubble can be held and dragged here, to look at the hold stage; a drop saves nothing.
                onDrop: { _, _ in })
            return sample
        }
    }

    #Preview("Today, sample") { TodayView.sample }
#endif

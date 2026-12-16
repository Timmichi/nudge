import SwiftUI

@main
struct UpNextMotionApp: App {
    @State private var tuning = Tuning()

    var body: some Scene {
        WindowGroup {
            RootView(resetTuning: { tuning = Tuning() })
                .environment(tuning)
                .preferredColorScheme(.light)
        }
    }
}

/// The phases of the all-clear moment (F3).
enum AllClearPhase { case bloom, collapse, blink, settled }

struct Celebration {
    let friend: String
    let bonus: Int?
    var secondBeat = false
    var jumping = false
}

/// One step that can be undone: bubbles to put back as they were, or a reminder.
struct UndoInfo {
    let id = UUID()
    var bubbles: [Bubble] = []
    var reminder: Reminder? = nil
    /// Undoing a call-off on its day gives the pip back and lets the day be cleared again.
    var brokeToday = false
    let text: String
    var stars: Int = 0
    /// A cleared day shows the streak the way the header does: the flame and the count.
    var streak: Int? = nil
}

/// The lost sheet's item: the streak it ended.
struct LostShown: Identifiable {
    let from: Int
    var id: Int { from }
}

struct Burst: Identifiable {
    let id = UUID()
    let origin: CGPoint
    let big: Bool
}

struct UpNextView: View {
    @Environment(Tuning.self) private var t
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Held here but not watched here: the frame counter and the bubbles' physics change every frame, so only the views
    /// that draw them (`Observing`) redraw with them. When all of Today redrew every frame, SwiftUI also refreshed any
    /// open sheet or panel every frame, which put its pickers back on the saved choice before a tap could save a new one.
    @State private var fps = FPSCounter()
    @State private var sim = Sim()

    /// The founder's real week. Today's board shows the bubbles of the day picked in the strip.
    @State private var week = Bubble.week
    @State private var selectedDay = 0
    /// The header said Today's own words when it last drew: a tab change rolls them, a day change keeps the fade.
    @State private var drewOwnWords = true
    @Environment(ChromeModel.self) private var chrome
    /// Today's reminders live in the chrome, so the bell's sheet and this board share them.
    private var reminders: [Reminder] {
        get { chrome.reminders }
        nonmutating set { chrome.reminders = newValue }
    }
    private var trayOpen: Bool {
        get { chrome.trayOpen }
        nonmutating set { chrome.trayOpen = newValue }
    }
    /// Completing reminders in a row climbs the chime's scale.
    @State private var reminderStep = 0
    @State private var lastReminderDone = Date.distantPast
    /// A reminder being added or opened: from the tray or the input's "+ Reminder", which live in the chrome.
    private var editingReminder: Reminder? {
        get { chrome.editingReminder }
        nonmutating set { chrome.editingReminder = newValue }
    }
    private var editingIsNew: Bool { chrome.editingIsNew }
    @State private var showWeek = false
    @State private var showUpFor: Bubble?
    @State private var promiseFor: Bubble?
    /// A rhythm nudge's sheet (tap the bubble), what Nudge has offered for each friend today, and who lives far away.
    @State private var editingNudge: Bubble?
    @State private var asks: [String: NudgeAsks] = [:]
    @State private var farAway: Set<String> = []
    /// A second skip in a row of a daily promise asks whether to end it (F12).
    @State private var confirmSkip: Bubble?
    @State private var skippedDays: Set<Int> = []
    /// Today was cleared and the streak went up (so it plays once, and undo can take it back).
    @State private var clearedToday = false
    /// Swiping between days: how far the board has slid, and whether this drag is paging.
    @State private var dayShift: CGFloat = 0
    @State private var paging = false
    /// Calling off today's promise asks first; once called off, today can't be cleared.
    @State private var confirmCallOff: Bubble?
    @State private var brokenToday = false
    /// One-time hints under the strip: 0 how to answer a bubble, 1 how to change days, 2 none.
    @State private var hintStage = 0
    /// Today's bubbles at the start of the day, in order, for the clear row and the pill ring.
    @State private var todayStart: [Bubble] = []
    /// Today's bubbles that left today without being done (moved, promised for later, called off, dismissed):
    /// they leave today's count, so 0 of 3 becomes 0 of 2 (founder, 2026-11-27).
    @State private var leftToday: Set<UUID> = []
    /// What's left of the undo window, 1 to 0, drawn as a ring round the toast.
    @State private var undoLeft: CGFloat = 1
    /// Today's people, opened from today's card.
    @State private var peopleOpen = false
    /// The morning after: yesterday's open bubbles wait here to be settled (Q23 e).
    @State private var toSettle: [Bubble] = []
    @State private var settleDay = ""
    @State private var settleBroken = false
    @State private var showCheckIn = false
    /// The check-in's answers so far, kept when Later closes it so Settle brings them back.
    @State private var checkInPicks: [UUID: CheckInAnswer] = [:]
    /// A day swipe is past the line (it clicks, and the next day's name goes solid).
    @State private var pageArmed = false
    @State private var lastPageClick = Date.distantPast
    private var bubbles: [Bubble] { week.filter { $0.day == selectedDay } }
    /// How many bubbles today still needs an answer for; the day is cleared at 0.
    private var todayLeft: Int { week.filter { $0.day == 0 }.count }
    @State private var heldID: UUID?
    @State private var dragPoint: CGPoint?
    /// Where the finger was when the bubble lifted: drops only respond once it has moved away,
    /// so picking up a bubble near an edge can't land it on a drop by accident.
    @State private var pickedUpAt: CGPoint?
    /// Drops only arm once the bubble has been carried clear of every drop, so letting go right after
    /// picking it up (or picking it up on top of one) never triggers anything.
    @State private var armed = false
    /// The bubble whose tap menu is open.
    @State private var menuFor: UUID?
    /// Lifted already on an action, in "hold to activate" mode: which one, and how far along.
    @State private var dwellDrop: Drop?
    @State private var dwellProgress: CGFloat = 0
    /// Where the bubble's centre was relative to the finger when it was picked up, so it moves with
    /// the finger from that spot instead of jumping to sit under it.
    @State private var grabOffset: CGSize = .zero
    @State private var hovered: Drop?
    @State private var stars = 45
    @State private var undo: UndoInfo?
    @State private var celebration: Celebration?
    @State private var allClear: AllClearPhase?
    @State private var doneFriends: [String] = []
    @State private var flameKick = false
    @State private var streakBurst: StreakBurst?
    @State private var starBoostAt: Date?
    /// The month ring arriving on the chip, and the streak-lost sheet (F7 tasks 9 and 10).
    @State private var ringStart: Date?
    @State private var lostFrom: Int?
    /// The streak panel's "Waiting on yesterday" moved to the next morning with yesterday waiting for answers;
    /// switching it off and on again brings back the same day.
    @State private var heldFromPanel: (day: String, left: [Bubble])?
    /// The warning looks that show their words now and then (the pill, the bubble): it's one of those moments.
    @State private var warnNow = false
    @State private var lastHoldEnd = Date.distantPast
    @State private var shakeAmount: CGFloat = 0
    @State private var shakeTravel: CGFloat = 0
    @State private var jolt = false
    @State private var orbit = 0.0
    @State private var orbitRadius: CGFloat = 0
    @State private var hintVisible = false
    /// True while a hold is in progress. It resets on its own if iOS cancels the gesture,
    /// which is how a cancelled hold is cleaned up instead of leaving the screen stuck.
    @GestureState private var holding = false

    // Scrolling the strip (the physics in Sim does the moving)
    @State private var scrolling = false
    /// The left-to-right order of the bubbles. It's rebuilt by least movement when bubbles come and go,
    /// so each one takes the nearest open spot instead of crossing the screen.
    @State private var stripIDs: [UUID] = []

    // A squash on lift and release
    @State private var wobbles: [UUID: Int] = [:]

    // Stars flying into the count, and bursts
    @State private var starChip = CGRect.zero
    @State private var areaFrame = CGRect.zero
    @State private var flying: [FlyingStar] = []
    @State private var pendingShares: [UUID: (Int, Int)] = [:]
    @State private var bursts: [Burst] = []

    /// Most important first: what costs a strike tonight, then more stars.
    private var ordered: [Bubble] {
        bubbles.sorted { ($0.costsStrikeTonight ? 1 : 0, $0.stars) > ($1.costsStrikeTonight ? 1 : 0, $1.stars) }
    }
    /// Four or fewer sit still in a fixed cluster; five or more become a strip you can scroll.
    private var usesGlobe: Bool { ordered.count > 4 && !t.stressTen }
    /// The bubbles in strip order. A bubble not yet placed (just added) goes at the end until rearranged.
    private var strip: [Bubble] {
        let byID = Dictionary(uniqueKeysWithValues: bubbles.map { ($0.id, $0) })
        let placed = stripIDs.compactMap { byID[$0] }
        let missing = ordered.filter { !stripIDs.contains($0.id) }
        return placed + missing
    }

    /// The first layout: the most important at the front (second from the left, biggest), then 4th on the
    /// left, 2nd and 3rd on the right, then 5th peeking in, 6th…
    private func defaultStrip() -> [UUID] {
        let o = ordered.map(\.id)
        guard o.count > 4, !t.stressTen else { return o }
        return [o[3], o[0], o[1], o[2]] + o.dropFirst(4)
    }

    /// After bubbles come or go: the most important takes the middle, and every other bubble in view
    /// takes the open spot nearest to where it is now (the path of least resistance). The rest wait
    /// off to the right, most important first.
    private func rearrange(_ size: CGSize) {
        let o = ordered
        let count = o.count > 4 && !t.stressTen ? 4 : min(o.count, t.stressTen ? 10 : 4)
        guard count > 0 else { stripIDs = []; return }
        let visible = Array(o.prefix(count))
        let globe = o.count > 4 && !t.stressTen
        let spots: [CGPoint] = globe ? (0..<4).map { sim.spot($0, at: sim.minScroll) } : (0..<count).map { slotPoint($0, size) }
        let middle = globe ? 1 : 0
        let open = Array(0..<count).filter { $0 != middle }
        let others = Array(visible.dropFirst())
        let offscreen = CGPoint(x: size.width * 1.2, y: zone(size).height * 0.5)
        func cost(_ b: Bubble, _ slot: Int) -> CGFloat {
            let p = sim.nodes[b.id]?.p ?? offscreen
            return hypot(p.x - spots[slot].x, p.y - spots[slot].y)
        }
        var best = open
        if open.count <= 5 {
            var bestCost = CGFloat.infinity
            for perm in permutations(open) {
                let c = zip(others, perm).reduce(CGFloat(0)) { $0 + pow(cost($1.0, $1.1), 2) }
                if c < bestCost { bestCost = c; best = perm }
            }
        }
        var slots = [UUID?](repeating: nil, count: count)
        slots[middle] = visible[0].id
        for (b, slot) in zip(others, best) { slots[slot] = b.id }
        stripIDs = slots.compactMap { $0 } + o.dropFirst(count).map(\.id)
    }

    private func permutations(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { i -> [[Int]] in
            var rest = items
            let first = rest.remove(at: i)
            return permutations(rest).map { [first] + $0 }
        }
    }
    private let baseSize: CGFloat = 158
    /// Room the bottom takes (dots, the reminders peek, the pill, the tabs): the bubbles live in the space above it.
    private var bottomInset: CGFloat { BottomChrome.todayHeight + 48 }
    private var held: Bubble? { bubbles.first { $0.id == heldID } }
    private var staged: Bool { heldID != nil || celebration != nil }
    private var hasRiskyOpen: Bool { bubbles.contains { $0.costsStrikeTonight } }

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 10) {
                // While hidden, Today's header says the list's words, so it rolls over to them as it fades out and back
                // as it fades in (the small line in A and B, the title in A only).
                Header(dateLine: chrome.tab == .today ? dateLine : chrome.shownLine,
                       dateColor: selectedDay == 0 && todayLeft > 0 && (t.evening || t.late) ? Palette.maroon : Palette.eyebrow,
                       title: chrome.tab == .today || !chrome.titleRolls ? ownTitle : chrome.shownTitle,
                       stars: stars, flameKick: false,
                       reduceMotion: reduceMotion, flickerScale: t.flickerScale, flickerAngle: t.flickerAngle,
                       streakBurst: streakBurst, starBoostAt: starBoostAt, t: t,
                       onStarChip: { starChip = $0 },
                       onWeek: { showWeek = true },
                       waitingOnYesterday: !toSettle.isEmpty || t.chipState == 2,
                       faces: facesAbove ? faceGroups : nil,
                       rollsTitle: chrome.titleRolls && (chrome.tab != .today || !drewOwnWords),
                       warning: streakWarning,
                       warnNow: warnNow,
                       flameAway: chrome.streakMoment != nil,
                       ringStart: ringStart,
                       onStreakChip: { chrome.streakChipFrame = $0 },
                       onStreakTap: streakChipTapped,
                       onStreakHold: { Haptics.shared.overDrop(t); chrome.showStreakLab = true })
                    // The bubble under the chip hangs over the day strip.
                    .zIndex(3)
                DayStrip(counts: Week.dates.indices.map { d in week.filter { $0.day == d }.count },
                         selected: selectedDay,
                         todayGroups: faceGroups,
                         dayFriends: Week.dates.indices.map { d in
                             var seen = Set<String>()
                             return week.filter { $0.day == d }.map(\.friend).filter { seen.insert($0).inserted }
                         },
                         todayDone: t.dayProgress == 0 ? 0 : todayFaces.filter(\.done).count,
                         todayTotal: t.dayProgress == 0 ? 0 : todayFaces.count,
                         todayRing: t.dayProgress == 1,
                         todayBroken: brokenToday,
                         evening: t.evening || t.late,
                         peopleOpen: peopleOpen,
                         onSelect: { d in
                             if d == 0 && selectedDay == 0 {
                                 Haptics.shared.offDrop(t)
                                 withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { peopleOpen.toggle() }
                             } else {
                                 peopleOpen = false
                                 goToDay(d)
                             }
                         })
                    .opacity(staged ? 0.3 : 1)
                    .allowsHitTesting(!staged)
                    .overlay(alignment: .top) {
                        if peopleOpen && selectedDay == 0 && heldID == nil {
                            TodayPeoplePanel(rows: peopleRows, done: todayFaces.filter(\.done).count, total: todayFaces.count,
                                             onPick: pickPerson,
                                             onClose: { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { peopleOpen = false } })
                                .offset(y: 80)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .zIndex(2)
                // Toasts (done, moved, undo) and the brief first-time hints drop in here, under the strip.
                undoTab.frame(height: 40)
                ZStack(alignment: .bottom) {
                    GeometryReader { geo in Observing(sim) { area(geo.size) } }
                        .coordinateSpace(name: "area")
                            .offset(x: dayShift)
                        .overlay(alignment: dayShift < 0 ? .trailing : .leading) { pageCue }
                        .overlay(alignment: .trailing) {
                            // Until the first day change: the next day peeks in at the edge.
                            if hintStage == 1 && !paging && heldID == nil && menuFor == nil && selectedDay < Week.dates.count - 1 {
                                NextDayPeek(name: "\(Week.short3[selectedDay + 1]) \(Week.dates[selectedDay + 1])") { goToDay(selectedDay + 1) }
                                    .offset(y: -40)
                                    .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { areaFrame = $0 }
                    VStack(spacing: 10) {
                        if !staged { Observing(sim) { dots }.frame(height: 28).transition(.opacity) }
                        // The reminders peek, the "Tell Nudge…" pill and the tabs float here, one glass group
                        // (RootView's BottomChrome).
                        Color.clear.frame(height: BottomChrome.todayHeight).allowsHitTesting(false)
                    }
                    .animation(.easeOut(duration: 0.25), value: staged)
                }
            }
            // The frame counter steps aside while the warning's words sit where it shows (looks 1 to 3).
            if t.showFPS && !(streakWarning != nil && t.warnLook != 0) { Observing(fps) { fpsBadge } }
            flyingLayer
        }
        .onChange(of: staged, initial: true) { _, now in chrome.staged = now }
        .onChange(of: selectedDay, initial: true) { _, d in chrome.trayDay = d }
        .onChange(of: chrome.tab == .today) { _, shown in drewOwnWords = shown }
        .onChange(of: dateLine, initial: true) { _, line in chrome.todayLine = line }
        .onChange(of: ownTitle, initial: true) { _, title in chrome.todayTitle = title }
        .onAppear {
            chrome.streakLanded = { m in streakLanded(m) }
            chrome.panelActions.scenario = { sc in scenario(sc) }
            chrome.panelActions.allClear = { playAllClear() }
            chrome.panelActions.streakDemo = { demo in playStreakDemo(demo) }
            chrome.panelActions.streakPlay = { play in playStreakLab(play) }
            chrome.trayActions = TrayActions(complete: completeReminder, delete: deleteReminder,
                                             threshold: { Haptics.shared.overDrop(t); sound { Sound.shared.overDrop() } })
        }
        .sheet(item: Binding(get: { lostFrom.map(LostShown.init) }, set: { lostFrom = $0?.from })) { lost in
            StreakLostSheet(from: lost.from, best: t.streakBest, missed: missedDays, t: t)
                .sheetLook(t.sheetLook)
        }
        .sheet(isPresented: $showWeek) {
            WeekSheet(week: week, reminders: reminders, selected: selectedDay, evening: t.evening || t.late) { d in
                showWeek = false
                goToDay(d)
            }
            .sheetLook(t.sheetLook)
        }
        .sheet(item: Binding(get: { editingReminder }, set: { editingReminder = $0 })) { r in
            ReminderDetail(reminder: r, isNew: editingIsNew, plans: plans, onSave: saveReminder,
                           onDelete: { deleteReminder(r) })
        }
        .sheet(item: $showUpFor) { b in
            ShowUpNowSheet(bubble: b) { result in showedUp(b, result) }
                .sheetLook(t.sheetLook)
        }
        .sheet(isPresented: $showCheckIn) {
            CheckInSheet(day: settleDay, items: toSettle, picks: $checkInPicks, onSubmit: submitCheckIn, onLater: {})
                .sheetLook(t.sheetLook)
        }
        .sheet(item: $confirmCallOff) { b in
            CallOffSheet(bubble: b, streak: t.streakDays, passesLeft: t.passesLeft,
                         onCallOff: { setAside(b, .callOff) },
                         onShowUpNow: { Task { try? await Task.sleep(for: .seconds(0.45)); showUpFor = b } })
            .sheetLook(t.sheetLook)
        }
        .sheet(item: $promiseFor) { b in
            PromiseSheet(bubble: b, onPromise: { d in promise(b, for: d) },
                         onShowUpNow: { Task { try? await Task.sleep(for: .seconds(0.45)); showUpFor = b } })
            .sheetLook(t.sheetLook)
        }
        .sheet(item: $editingNudge) { b in
            NudgeSheet(bubble: b, farAway: $farAway,
                       asks: Binding(get: { asks[b.friend] ?? NudgeAsks() }, set: { asks[b.friend] = $0 }),
                       onSave: { title, kind in saveNudge(b, title: title, kind: kind) })
            .sheetLook(t.sheetLook)
        }
        .confirmationDialog("That's two skips in a row", isPresented: Binding(get: { confirmSkip != nil }, set: { if !$0 { confirmSkip = nil } }),
                            titleVisibility: .visible, presenting: confirmSkip) { b in
            Button("Skip anyway") { skip(b) }
            Button("End “\(b.title) every day”", role: .destructive) { endRegular(b) }
            Button("Keep it", role: .cancel) {}
        } message: { b in
            Text("One skip in a row won't count against you. Do you want to end \(b.title.lowercased()) every day instead?")
        }
        .onAppear {
            // Bubble.week makes new ids each time, so the clear row starts from the same copy as the board.
            todayStart = week.filter { $0.day == 0 }
            if t.showFPS { fps.start() }
            Sound.shared.setVolume(t.soundVolume)
            Sound.shared.setPlaysOnSilent(t.soundOnSilent)
        }
        .onChange(of: t.showFPS) { _, on in on ? fps.start() : fps.stop() }
        .onChange(of: t.soundVolume) { _, v in Sound.shared.setVolume(v) }
        .onChange(of: t.soundOnSilent) { _, on in Sound.shared.setPlaysOnSilent(on) }
        .task(id: flickerKey) { await flickerLoop() }
        .task(id: warnCycleKey) { await warnCycle() }
        .task { await streakDemo() }
        .onChange(of: t.chipState) { _, state in chipStateChanged(to: state) }
        .onChange(of: holding) { was, now in
            if was && !now {
                if let held { endHold(held) }
            }
        }
        .onAppear {
            sim.onEnd = { Haptics.shared.bump(t) }
            sim.start()
        }
        .onChange(of: reduceMotion, initial: true) { _, r in sim.floatOn = !r }
        .onChange(of: staged) { _, on in sim.staged = on }
    }

    private func sound(_ play: () -> Void) { if t.sound { play() } }

    // MARK: Bubble area

    private func area(_ size: CGSize) -> some View {
        ZStack {
            if let held {
                // The friend stands large with their name and pips at the left. The actions are drawn
                // after the bubbles, so the held bubble passes behind them and the words stay readable.
                let hold = holdSize(size)
                // Just the pills: no outline on the body, nothing at the feet (founder, 2026-11-26).
                // The soft shadow is only what grounds the friend, not a target.
                Ellipse()
                    .fill(RadialGradient(colors: [Palette.ink.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: 80))
                    .frame(width: size.width * 0.38, height: 24)
                    .position(x: size.width / 2, y: hold.height * 0.955)
                // The friend stays still; only their expression changes (Noah has happy art; the others
                // need expression art: hopeful for Show up now, glad for done, let down for Call it off).
                let happy = held.friend == "noah" && hovered != nil && hovered?.role != .aside
                ZStack {
                    Image(happy ? "noah-happy" : Friend.avatar(held.friend))
                        .resizable().scaledToFit()
                        .id(happy)
                        .transition(.opacity)
                }
                .frame(height: hold.height * 0.58)
                .animation(.easeInOut(duration: 0.2), value: happy)
                .position(x: size.width / 2, y: hold.height * 0.66)
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                FriendName(friend: held.friend, name: held.who)
                    .position(x: size.width * 0.17, y: hold.height * 0.7)
                    .transition(.opacity)
            }

            if t.bubbleLook == 0 {
                bubbleLayer(size)
            } else {
                GlassEffectContainer(spacing: 20) { bubbleLayer(size) }
            }

            if let held {
                let hold = holdSize(size)
                ForEach(Drop.drops(for: held), id: \.self) { drop in
                    let on = hovered == drop
                    // Grows in place (style 0, and setting aside in style 2); otherwise it jumps to the top
                    // and leaves a ghost outline here, so you can still see what you're on.
                    let jumps = on && (t.hoverStyle == 1 || (t.hoverStyle == 2 && drop.role != .aside))
                    DropView(drop: drop, hovered: on && !jumps, jump: 0, tucked: drop.role == .aside, ghost: jumps)
                        .opacity(hovered == nil || on ? 1 : 0.3)
                        .frame(width: drop.role == .aside ? nil : 200, alignment: .trailing)
                        .position(drop.role == .aside ? point(drop.spot, in: hold)
                                  : CGPoint(x: size.width - 16 - 100, y: point(drop.spot, in: hold).y))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                letGoBanner(hold)
            }

            if let id = menuFor, let b = bubbles.first(where: { $0.id == id }), let node = sim.nodes[id] {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil } }
                let r = baseSize * node.scale / 2
                let below = node.p.y < zone(size).height * 0.5
                BubbleMenu(bubble: b, act: { d in
                    withAnimation(.easeOut(duration: 0.2)) { menuFor = nil }
                    perform(d, b)
                }, edit: { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil } })
                .position(x: min(max(node.p.x, 135), size.width - 135),
                          y: below ? node.p.y + r + 110 : node.p.y - r - 110)
                .transition(.scale(scale: 0.85, anchor: below ? .top : .bottom).combined(with: .opacity))
            }

            ForEach(bursts) { b in
                ParticleBurst(origin: b.origin, count: b.big ? 44 : 22, power: b.big ? 230 : 140,
                              colors: b.big ? [Palette.gold, .white, Color(red: 1, green: 0.85, blue: 0.4)] : [Palette.gold, .white])
                Shockwave(origin: b.origin, color: b.big ? Palette.gold : .white)
            }

            // First-time hint: quiet grey words in the background under the bubbles, breathing slowly, until
            // you've done what it says (one hold-and-drop, then one change of day). Not a pill, no timer.
            if hintStage < 2 && heldID == nil && celebration == nil && allClear == nil && menuFor == nil
                && !(usesGlobe && sim.teaseMore) {
                HintLine(icon: hintStage == 0 ? "hand.tap" : "hand.draw",
                         text: hintStage == 0 ? "Hold a bubble, then drag it to an action" : "Swipe sideways to see other days")
                    .id(hintStage)
                    .position(x: size.width / 2, y: zone(size).height + 6)
                    .transition(.opacity)
            }

            if usesGlobe && sim.teaseMore && heldID == nil && celebration == nil {
                MoreHint(count: max(strip.count - 4, 0))
                    .position(x: size.width / 2, y: zone(size).height + 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            if let celebration { celebrationView(celebration, size) }
            if let allClear { allClearView(allClear, size) }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(jolt ? 1.03 : 1)
        .contentShape(Rectangle())
        .simultaneousGesture(spinGesture)
        .onChange(of: layoutKey(size), initial: true) { _, _ in feedSim(size) }
        .onChange(of: t.spinResponse, initial: true) { _, v in sim.settleResponse = v }
        .onChange(of: t.spinDamping, initial: true) { _, v in sim.settleDamping = v }
        .onChange(of: Set(bubbles.map(\.id)), initial: true) { old, new in
            if stripIDs.isEmpty || old.isEmpty || new.count > old.count + 1 {
                stripIDs = defaultStrip()
            } else {
                rearrange(size)
                sim.glide(to: sim.minScroll)
            }
        }
        .onChange(of: t.stressTen) { _, _ in stripIDs = defaultStrip() }
    }

    /// Everything the physics needs to know about the layout; when it changes, the physics is told.
    private func layoutKey(_ size: CGSize) -> String {
        "\(strip.map(\.id))-\(t.stressTen)-\(Int(size.width))x\(Int(size.height))"
    }

    private func feedSim(_ size: CGSize) {
        sim.zone = zone(size)
        sim.base = baseSize
        if usesGlobe {
            sim.fixedSlots = nil
            sim.order = strip.map(\.id)
        } else {
            let list = Array(strip.prefix(t.stressTen ? 10 : 4))
            sim.fixedSlots = Dictionary(uniqueKeysWithValues: list.enumerated().map { i, b in (b.id, (slotPoint(i, size), slotSize(i))) })
            sim.order = list.map(\.id)
        }
    }

    @ViewBuilder private func bubbleLayer(_ size: CGSize) -> some View {
        let list = usesGlobe ? strip : Array(strip.prefix(t.stressTen ? 10 : 4))
        ZStack {
            ForEach(list) { bubble in
                let isHeld = bubble.id == heldID
                let node = sim.nodes[bubble.id]
                // One view per bubble whether held or not, so a hold in progress is never torn down.
                BubbleView(bubble: bubble, size: baseSize, evening: t.evening || t.late, look: t.bubbleLook, rings: t.dayProgress == 0)
                    .modifier(Flatten(on: t.bubbleLook == 0))

                    .opacity(menuFor != nil ? (bubble.id == menuFor ? 1 : 0.25) : (!staged || isHeld ? 1 : t.fadeOthers))
                    .animation(.easeInOut(duration: 0.3), value: staged)
                    .gesture(holdGesture(bubble, size: size))
                    .simultaneousGesture(TapGesture().onEnded { openActions(bubble) })
                    .keyframeAnimator(initialValue: Squash(), trigger: wobbles[bubble.id] ?? 0) { content, s in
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
                    .scaleEffect(isHeld ? heldScale : (node?.scale ?? 1))
                    .opacity(isHeld ? 1 : (node?.opacity ?? 0))
                    .position(isHeld ? (dragPoint ?? node?.p ?? .zero) : (node?.p ?? CGPoint(x: size.width / 2, y: size.height / 3)))
                    .zIndex(isHeld ? 100 : Double(node?.scale ?? 0))
                    .allowsHitTesting(isHeld || (node?.opacity ?? 0) > 0.5)
                    .transition(.asymmetric(insertion: .opacity, removal: .scale(scale: 1.35).combined(with: .opacity)))
            }
        }
    }

    /// Any bubble you pick up becomes the same comfortable size, and shrinks over a drop so the word shows.
    private var heldScale: CGFloat { 150 / baseSize * t.liftScale * (hovered == nil ? 1 : 0.5) }

    /// The top while holding: "Drag onto an action", or the action itself, "Let go: …" (magenta, dark for
    /// setting aside). A bubble that lifted already on an action waits 0.6 s there silently, then shows it.
    @ViewBuilder private func letGoBanner(_ hold: CGSize) -> some View {
        Group {
            if let hovered {
                HStack(spacing: 6) {
                    Image(systemName: hovered.icon).font(.system(size: 13, weight: .bold))
                    Text(hovered.letGoText).font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 38)
                .background(Capsule().fill(hovered.role == .aside ? Palette.ink : Palette.maroon))
                .shadow(color: (hovered.role == .aside ? Palette.ink : Palette.maroon).opacity(0.4), radius: 12, y: 4)
                .id(hovered)
                .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
            } else {
                // Plain words with a drag icon, not a pill, so it never looks like one of the actions.
                HStack(spacing: 6) {
                    Image(systemName: "hand.draw").font(.system(size: 14, weight: .semibold))
                    Text("Drag onto an action").font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(Palette.inkSoft)
                .frame(height: 32)
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: hovered)
        .position(x: hold.width / 2, y: 20)
        .allowsHitTesting(false)
    }

    /// The space above the bottom bar, where the bubbles live; and the space above the tab bar while holding.
    private func zone(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: max(size.height - bottomInset, 300)) }
    private func holdSize(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: size.height - 76) }

    // Static layout (5 or fewer, or the ten-bubble stress test), filling the space above the bar
    private static let slots: [UnitPoint] = [
        UnitPoint(x: 0.5, y: 0.5), UnitPoint(x: 0.25, y: 0.18), UnitPoint(x: 0.76, y: 0.19),
        UnitPoint(x: 0.5, y: 0.84), UnitPoint(x: 0.78, y: 0.8),
        UnitPoint(x: 0.5, y: 0.06), UnitPoint(x: 0.1, y: 0.5), UnitPoint(x: 0.9, y: 0.5),
        UnitPoint(x: 0.5, y: 0.95), UnitPoint(x: 0.5, y: 0.75),
    ]
    private func slotSize(_ index: Int) -> CGFloat { t.stressTen ? (index == 0 ? 160 : 112) : (index == 0 ? 190 : 150) }
    private func slotPoint(_ index: Int, _ size: CGSize) -> CGPoint { point(Self.slots[index % Self.slots.count], in: zone(size)) }
    private func point(_ p: UnitPoint, in size: CGSize) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    // MARK: Hold and drop (F6)

    /// Hold still for 0.3 s and the bubble lifts (with a haptic), even before the finger moves.
    /// Moving sooner is a scroll; letting go sooner is a tap (the menu).
    private func holdGesture(_ bubble: Bubble, size: CGSize) -> some Gesture {
        LongPressGesture(minimumDuration: t.holdDelay, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("area")))
            .updating($holding) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if heldID != bubble.id { beginHold(bubble) }
                if let drag { moveHeld(to: drag.location, size: size) }
            }
            .onEnded { value in
                guard case .second(true, _) = value else { return }
                endHold(bubble)
            }
    }

    private func openActions(_ bubble: Bubble) {
        guard heldID == nil, Date().timeIntervalSince(lastHoldEnd) > 0.3 else { return }
        if menuFor != nil { withAnimation(.easeOut(duration: 0.2)) { menuFor = nil }; return }
        Haptics.shared.offDrop(t)
        // A rhythm nudge opens its sheet (to change what it is); the rest open the actions menu.
        if bubble.kind == .rhythm {
            editingNudge = bubble
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { menuFor = bubble.id }
    }

    private func beginHold(_ bubble: Bubble) {
        scrolling = false
        peopleOpen = false
        wobbles[bubble.id, default: 0] += 1
        sim.held = bubble.id
        sim.heldRadius = 75 * t.liftScale
        Haptics.shared.lift(t)
        sound { Sound.shared.lift() }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { heldID = bubble.id }
    }

    private func moveHeld(to location: CGPoint, size: CGSize) {
        if pickedUpAt == nil {
            pickedUpAt = location
            let start = sim.nodes[heldID ?? UUID()]?.p ?? location
            grabOffset = CGSize(width: start.x - location.x, height: start.y - location.y)
        }
        // Over a drop the bubble eases onto the finger, so the drop it's on is clear.
        let pull: CGFloat = hovered == nil ? 1 : 0.3
        dragPoint = CGPoint(x: location.x + grabOffset.width * pull, y: location.y + grabOffset.height * pull)
        guard let held else { return }
        let hold = holdSize(size)
        let over = Drop.drops(for: held)
            .map { d -> (Drop, CGFloat) in
                let p = point(d.spot, in: hold)
                // The body and the cloud are big targets, so they catch from further away.
                let r = d.role == .aside ? t.dropRadius : t.dropRadius * 1.4
                return (d, hypot(p.x - location.x, p.y - location.y) / r)
            }
            .filter { $0.1 < 1 }
            .min { $0.1 < $1.1 }?.0
        // Once the bubble has been clear of every action, actions respond as soon as it's over one.
        // If it lifted already on one: live right away, or hold there to activate (a bar fills).
        var near: Drop? = nil
        if armed {
            near = over
        } else if over == nil {
            armed = true
            dwellDrop = nil
        } else if t.liftOnAction == 1 {
            armed = true
            near = over
        } else if dwellDrop != over, let over {
            startDwell(over)
        }
        sim.heldPoint = dragPoint
        sim.heldRadius = 75 * t.liftScale * (near == nil ? 1 : 0.62)
        if near != hovered {
            if near != nil {
                Haptics.shared.overDrop(t)
                sound { Sound.shared.overDrop() }
            } else {
                Haptics.shared.offDrop(t)
            }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovered = near }
        }
    }

    private func startDwell(_ drop: Drop) {
        dwellDrop = drop
        dwellProgress = 0
        withAnimation(.linear(duration: t.dwellTime)) { dwellProgress = 1 }
        let id = heldID
        Task {
            try? await Task.sleep(for: .seconds(t.dwellTime))
            guard dwellDrop == drop, heldID == id, heldID != nil, !armed else { return }
            armed = true
            dwellDrop = nil
            Haptics.shared.overDrop(t)
            sound { Sound.shared.overDrop() }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hovered = drop }
        }
    }

    private func endHold(_ bubble: Bubble) {
        guard heldID == bubble.id else { return }
        lastHoldEnd = Date()
        let drop = hovered
        hovered = nil
        pickedUpAt = nil
        grabOffset = .zero
        armed = false
        dwellDrop = nil
        sim.held = nil
        sim.heldPoint = nil
        perform(drop, bubble)
    }

    /// What an action does, whether it came from a drop or from the tap menu.
    private func perform(_ drop: Drop?, _ bubble: Bubble) {
        if drop != nil && hintStage == 0 { withAnimation(.easeInOut(duration: 0.4)) { hintStage = 1 } }
        if drop == .callOff {
            wobbles[bubble.id, default: 0] += 1
            withAnimation(.spring(response: t.returnResponse, dampingFraction: t.returnDamping)) {
                heldID = nil
                dragPoint = nil
            }
            Task {
                try? await Task.sleep(for: .seconds(0.3))
                confirmCallOff = bubble
            }
            return
        }
        switch drop?.role {
        case .done: didIt(bubble)
        case .aside: setAside(bubble, drop ?? .dismiss)
        case .commit, nil:
            if drop != nil {
                Haptics.shared.setAside(t)
                sound { Sound.shared.setAside() }
            }
            wobbles[bubble.id, default: 0] += 1
            withAnimation(.spring(response: t.returnResponse, dampingFraction: t.returnDamping)) {
                heldID = nil
                dragPoint = nil
            }
            // The bubble floats back first, then its sheet comes up.
            if drop == .showUpNow || drop == .promise {
                Task {
                    try? await Task.sleep(for: .seconds(0.3))
                    if drop == .showUpNow { showUpFor = bubble } else { promiseFor = bubble }
                }
            }
        }
    }

    // MARK: Actions

    /// Saving a rhythm nudge's sheet: its words, what it counts as, and that kind's stars.
    private func saveNudge(_ bubble: Bubble, title: String, kind: CatchUpKind) {
        guard let i = week.firstIndex(where: { $0.id == bubble.id }) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            week[i].title = title
            week[i].counts = kind
            week[i].stars = kind.stars
        }
    }

    private func didIt(_ bubble: Bubble) {
        guard let index = week.firstIndex(where: { $0.id == bubble.id }) else { return }
        let at = dragPoint ?? CGPoint(x: areaFrame.width / 2, y: areaFrame.height / 2)
        Haptics.shared.didIt(t)
        sound { Sound.shared.didIt() }
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.28)) {
            _ = week.remove(at: index)
            heldID = nil
            dragPoint = nil
        }
        doneFriends.append(bubble.friend)
        showUndo(UndoInfo(bubbles: [bubble], text: "\(bubble.title) · done", stars: bubble.stars))
        if !reduceMotion { burst(at: at, big: false) }
        sendStars(bubble.stars, from: at, pieces: min(8, max(3, bubble.stars / 5)))
        celebrate(bubble)
        // The last thing that would cost a strike tonight is done: the streak is safe, the flame jumps.
        if bubble.costsStrikeTonight && !hasRiskyOpen {
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                playStreak(.saved)
            }
        }
    }

    /// Setting aside answers the bubble for that day: Not today moves it to tomorrow, Skip drops one date of a
    /// daily promise for free, Call it off counts as broken on its day and is free before, Dismiss and Let it
    /// go let a nudge go at no cost.
    private func setAside(_ bubble: Bubble, _ drop: Drop) {
        if drop == .skip && (skippedDays.contains(bubble.day - 1) || skippedDays.contains(bubble.day + 1)) {
            withAnimation(.spring(response: t.returnResponse, dampingFraction: t.returnDamping)) {
                heldID = nil
                dragPoint = nil
            }
            confirmSkip = bubble
            return
        }
        guard let index = week.firstIndex(where: { $0.id == bubble.id }) else { return }
        Haptics.shared.setAside(t)
        sound { Sound.shared.setAside() }
        withAnimation(.easeOut(duration: 0.25)) {
            if drop == .notToday, bubble.day < Week.dates.count - 1 {
                week[index].day += 1
            } else {
                _ = week.remove(at: index)
            }
            heldID = nil
            dragPoint = nil
        }
        if drop == .skip { skippedDays.insert(bubble.day) }
        if bubble.day == 0 { leftToday.insert(bubble.id) }
        if drop == .callOff {
            brokenToday = true
            Friend.pips[bubble.friend] = max((Friend.pips[bubble.friend] ?? 3) - 1, 1)
        }
        let next = Week.names[min(bubble.day + 1, Week.names.count - 1)]
        let text = switch drop {
        case .notToday: bubble.kind == .rhythm && bubble.rhythmDue == bubble.day + 1 ? "Moved to \(next) · it's due then" : "Moved to \(next)"
        case .skip: "Skipped \(Week.abbr[bubble.day].capitalized) · won't count against you"
        case .callOff: "Called off · \(bubble.who) −1 pip"
        case .callOffFree: "Called off · won't count against you"
        default: "Dismissed"
        }
        showUndo(UndoInfo(bubbles: [bubble], brokeToday: drop == .callOff, text: text))
        checkCleared()
    }

    private func skip(_ bubble: Bubble) {
        skippedDays.removeAll()
        setAside(bubble, .skip)
    }

    /// Ending a daily promise removes its future dates; today's stays (F12). Never a miss.
    private func endRegular(_ bubble: Bubble) {
        let future = week.filter { $0.regular && $0.title == bubble.title && $0.day > 0 }
        Haptics.shared.setAside(t)
        withAnimation(.easeOut(duration: 0.25)) { week.removeAll { b in future.contains { $0.id == b.id } } }
        showUndo(UndoInfo(bubbles: future, text: "Ended · \(bubble.title) every day"))
    }

    /// Back from Show up now: the kind's done words count as done; otherwise it stays as it was.
    private func showedUp(_ bubble: Bubble, _ result: ShowUpResult) {
        switch result {
        case .done:
            Task {
                try? await Task.sleep(for: .seconds(0.35))
                didIt(bubble)
            }
        case .notReached:
            showUndo(UndoInfo(text: "Still open · try \(bubble.who) again later"))
        case .notYet:
            break
        }
    }

    /// A nudge dropped on Promise becomes a promise for the day picked. Promised for a later day, it leaves
    /// today's board, which answers it for today.
    private func promise(_ bubble: Bubble, for day: Int) {
        guard let index = week.firstIndex(where: { $0.id == bubble.id }) else { return }
        Haptics.shared.didIt(t)
        sound { Sound.shared.didIt() }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            week[index].kind = .promise
            week[index].day = day
            week[index].due = true
            week[index].rhythmDue = nil
            week[index].madeAhead = day > bubble.day
            week[index].label = day == 0 ? "PROMISE" : "PROMISE · \(Week.abbr[day])"
        }
        if bubble.day == 0 && day > 0 { leftToday.insert(bubble.id) }
        showUndo(UndoInfo(bubbles: [bubble], text: day == 0 ? "Promised for today" : "Promised for \(Week.names[day])"))
        checkCleared()
    }

    /// The day is cleared once nothing on today's board is left unanswered.
    private func checkCleared() {
        guard selectedDay == 0, todayLeft == 0, !clearedToday else { return }
        clearedToday = true
        // A promise was called off today: nothing is left, but the day isn't cleared, so no moment.
        if brokenToday {
            withAnimation(.easeInOut(duration: 0.5)) { allClear = .settled }
        } else {
            dayCleared()
        }
    }

    // MARK: The week (layout B)

    private var ownTitle: String { selectedDay == 0 ? "Today" : Week.short3[selectedDay] }

    /// As in the app: the date alone on every day (2026-12-15, for the tab-change try).
    private var dateLine: String { Week.short[selectedDay] }

    /// The faces sit in the line above the title (instead of the date) on today.
    private var facesAbove: Bool { t.showFaces && selectedDay == 0 && !faceGroups.isEmpty }

    /// Swaps the day in one frame, with no animation: the old day's bubbles, words and reminders are gone
    /// (they've already slid off), so nothing cross-fades or grows on the way out.
    private func selectDay(_ day: Int) {
        guard day != selectedDay else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            sim.snapNew = true
            menuFor = nil
            trayOpen = false
            allClear = day == 0 && todayLeft == 0 ? .settled : nil
            selectedDay = day
        }
    }

    /// Going to another day slides the board: the old day carries on out the way the finger was going, and
    /// the new one slides in from the other side with its bubbles already in place.
    private func goToDay(_ day: Int) {
        guard day != selectedDay, Week.dates.indices.contains(day) else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { dayShift = 0 }
            return
        }
        if hintStage == 1 { withAnimation { hintStage = 2 } }
        // One click per change of day: a quick swipe already clicked as it crossed the line a moment ago.
        if Date().timeIntervalSince(lastPageClick) > 0.35 { Haptics.shared.overDrop(t) }
        let w = max(areaFrame.width, 320)
        let forward = day > selectedDay
        withAnimation(.easeIn(duration: 0.14)) { dayShift = forward ? -w : w }
        Task {
            try? await Task.sleep(for: .seconds(0.15))
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) { dayShift = forward ? w * 0.5 : -w * 0.5 }
            selectDay(day)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { dayShift = 0 }
        }
    }

    /// Today's bubbles as faces for the clear row: answered once they've left today's board.
    /// Today's people for the list: each friend's bubbles on today and which are done, open friends first.
    private var peopleRows: [PersonRow] {
        let open = Set(week.filter { $0.day == 0 }.map(\.id))
        let started = Set(todayStart.map(\.id))
        let all = (todayStart + week.filter { $0.day == 0 && !started.contains($0.id) }).filter { !leftToday.contains($0.id) }
        var order: [String] = []
        var byFriend: [String: [Bubble]] = [:]
        for b in all {
            if byFriend[b.friend] == nil { order.append(b.friend) }
            byFriend[b.friend, default: []].append(b)
        }
        let rows = order.map { f in
            PersonRow(friend: f, who: byFriend[f]?.first?.who ?? f,
                      items: (byFriend[f] ?? []).map { (title: $0.title, done: !open.contains($0.id)) })
        }
        return rows.filter { $0.left > 0 } + rows.filter { $0.left == 0 }
    }

    /// From today's people: open that friend's first open bubble's menu.
    private func pickPerson(_ friend: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { peopleOpen = false }
        guard let b = ordered.first(where: { $0.friend == friend }) else {
            showUndo(UndoInfo(text: "All done for \(peopleRows.first { $0.friend == friend }?.who ?? "them") today"))
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.25))
            Haptics.shared.offDrop(t)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { menuFor = b.id }
        }
    }

    /// One face per friend, in the order their first bubble came; how many bubbles and how many answered.
    private var faceGroups: [FaceGroup] {
        var order: [String] = []
        var total: [String: Int] = [:], done: [String: Int] = [:]
        for f in todayFaces {
            if total[f.friend] == nil { order.append(f.friend) }
            total[f.friend, default: 0] += 1
            if f.done { done[f.friend, default: 0] += 1 }
        }
        return order.map { FaceGroup(friend: $0, total: total[$0] ?? 0, done: done[$0] ?? 0) }
    }

    private var todayFaces: [(id: UUID, friend: String, done: Bool)] {
        let open = Set(week.filter { $0.day == 0 }.map(\.id))
        let started = Set(todayStart.map(\.id))
        // Anything added to today since the morning (a promise made for today) joins the row.
        let added = week.filter { $0.day == 0 && !started.contains($0.id) }
        return (todayStart + added).filter { !leftToday.contains($0.id) }
            .map { (id: $0.id, friend: $0.friend, done: !open.contains($0.id)) }
    }

    /// While swiping to another day, its name waits at the edge and goes solid once letting go will change day.
    @ViewBuilder private var pageCue: some View {
        let target = selectedDay + (dayShift < 0 ? 1 : -1)
        if paging, dayShift != 0, Week.dates.indices.contains(target) {
            let p = min(abs(dayShift) / (t.pageDistance * t.pageFollow), 1)
            HStack(spacing: 4) {
                if dayShift > 0 { Image(systemName: "chevron.left").font(.system(size: 12, weight: .heavy)) }
                Text(target == 0 ? "Today" : "\(Week.short3[target]) \(Week.dates[target])")
                    .font(.system(size: 14, weight: .bold))
                if dayShift < 0 { Image(systemName: "chevron.right").font(.system(size: 12, weight: .heavy)) }
            }
            .foregroundStyle(pageArmed ? .white : Palette.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .background(Capsule().fill(pageArmed ? Palette.ink : .white.opacity(0.85)))
            .scaleEffect(pageArmed ? 1.08 : 0.9)
            .opacity(Double(p))
            .padding(.horizontal, 10)
            .offset(y: -60)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pageArmed)
            .allowsHitTesting(false)
        }
    }

    /// Midnight passes: whatever is still open on today leaves the board and waits to be settled, and the
    /// strip moves on a day. The check-in opens first (Q23 e). A daily promise's next date is already there,
    /// so a missed one doesn't come back as an extra nudge.
    private func nextMorning(openCheckIn: Bool = true) {
        var left = week.filter { $0.day == 0 }
        if left.isEmpty && !clearedToday && !brokenToday {
            resetBubbles()
            left = week.filter { $0.day == 0 }
        }
        let wasBroken = brokenToday
        settleDay = Week.names[0]
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            week.removeAll { $0.day == 0 }
            for i in week.indices {
                week[i].day -= 1
                if let d = week[i].rhythmDue { week[i].rhythmDue = d - 1 }
            }
            reminders.removeAll { $0.day == 0 }
            for i in reminders.indices { reminders[i].day -= 1 }
            Week.start += 1
            week.append(Bubble(friend: "priya", who: "Rachel", title: "Call Rachel", label: "DAILY PROMISE",
                               stars: 20, kind: .promise, day: 7, due: true, regular: true))
            todayStart = week.filter { $0.day == 0 }
            leftToday = []
            skippedDays = []
            clearedToday = false
            brokenToday = false
            allClear = nil
            selectedDay = 0
            dayShift = 0
            undo = nil
        }
        // A call-off yesterday already settled the day as not cleared; otherwise the leftovers decide.
        toSettle = left
        checkInPicks = [:]
        settleBroken = wasBroken
        if left.isEmpty {
            if wasBroken { finishSettle(itself: false) }
            return
        }
        guard openCheckIn else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            showCheckIn = true
        }
    }

    /// Submit: every row has an answer, so each counts now, one after another, then the day settles.
    private func submitCheckIn() {
        let answers = toSettle.compactMap { b in checkInPicks[b.id].map { (b, $0) } }
        checkInPicks = [:]
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            for (b, a) in answers {
                settle(b, a)
                try? await Task.sleep(for: .seconds(0.18))
            }
        }
    }

    /// One answer in the check-in. Yes and Did it count for yesterday (stars, quietly); No breaks the promise;
    /// Move to today puts it on today's board, where it counts from now.
    private func settle(_ b: Bubble, _ a: CheckInAnswer) {
        switch a {
        case .yes, .didIt:
            let bonus = b.kind == .promise && b.madeAhead ? b.stars / 2 : 0
            Haptics.shared.didIt(t)
            sound { Sound.shared.didIt() }
            withAnimation(.snappy) { stars += b.stars + bonus }
            starBoostAt = Date()
        case .no:
            settleBroken = true
            Friend.pips[b.friend] = max((Friend.pips[b.friend] ?? 3) - 1, 1)
            Haptics.shared.setAside(t)
        case .letGo:
            Haptics.shared.setAside(t)
        case .moveToday:
            Haptics.shared.setAside(t)
            var moved = b
            moved.day = 0
            if moved.kind == .rhythm { moved.rhythmDue = 0 }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { week.append(moved) }
        }
        toSettle.removeAll { $0.id == b.id }
        if toSettle.isEmpty {
            Task {
                try? await Task.sleep(for: .seconds(0.6))
                finishSettle(itself: false)
            }
        }
    }

    /// Yesterday is settled: cleared (the streak goes up) or not (a pass covers it, or the streak starts over).
    private func finishSettle(itself: Bool) {
        let day = settleDay
        if settleBroken {
            if t.passesLeft > 0 {
                withAnimation(.snappy) { t.passesLeft -= 1 }
                showUndo(UndoInfo(text: itself ? "\(day) closed unanswered · a pass kept your streak" : "\(day) had nothing done · a pass kept your streak"))
            } else {
                withAnimation(.snappy) { t.streakDays = 0 }
                showUndo(UndoInfo(text: "\(day) had nothing done · your streak ended"))
            }
        } else {
            showUndo(UndoInfo(text: "\(day) done", streak: t.streakDays + 1))
            startMoment(from: t.streakDays, to: t.streakDays + 1)
        }
        settleBroken = false
    }

    /// The first thing tomorrow, for the all-clear: "Sat · Dinner for Mom & Dad".
    private var nextUp: String? {
        guard let b = week.filter({ $0.day == 1 }).max(by: { $0.stars < $1.stars }) else { return nil }
        return "\(Week.short3[1]) · \(b.title)"
    }

    /// Set-ups from the tuning panel.
    private func scenario(_ sc: Scenario) {
        switch sc {
        case .week:
            resetBubbles()
        case .busyToday:
            resetBubbles()
            // Friday's three plus three: six, so the bubbles scroll. Rachel has two today (the daily call and
            // lunch), to show two bubbles for one friend.
            week += [Bubble(friend: "priya", who: "Rachel", title: "Lunch with Rachel", label: "PROMISE · 12 PM",
                            stars: 40, kind: .promise, day: 0, due: true, madeAhead: true),
                     Bubble(friend: "sam", who: "Mathias", title: "Help Mathias move his couch", label: "PROMISE · 2 PM",
                            stars: 40, kind: .promise, day: 0, due: true, madeAhead: true),
                     Bubble(friend: "mom", who: "Mom & Dad", title: "Ask Mom & Dad what to bring tomorrow", label: "",
                            stars: 5, kind: .justInTime, day: 0)]
            todayStart = week.filter { $0.day == 0 }
        case .hints:
            withAnimation { hintStage = 0 }
        case .nextMorning:
            nextMorning()
        case .settleItself:
            guard !toSettle.isEmpty else { return }
            toSettle = []
            checkInPicks = [:]
            settleBroken = true
            finishSettle(itself: true)
        }
    }

    // MARK: Reminders

    /// What a reminder can belong to: the promises in the week.
    private var plans: [String] {
        var seen = Set<String>()
        return week.filter { $0.kind == .promise }.map(\.title).filter { seen.insert($0).inserted }
    }

    /// Completing: a rising chime if you do several in a row, then it moves under Done. Never counts toward the day.
    private func completeReminder(_ r: Reminder, _ done: Bool) {
        if done {
            reminderStep = Date().timeIntervalSince(lastReminderDone) < 4 ? reminderStep + 1 : 0
            lastReminderDone = Date()
            Haptics.shared.starLand(t, reminderStep + 3)
            sound { Sound.shared.reminderDone(reminderStep) }
        } else {
            Haptics.shared.offDrop(t)
        }
        Task {
            try? await Task.sleep(for: .seconds(done ? 0.45 : 0.2))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                if let i = reminders.firstIndex(where: { $0.id == r.id }) { reminders[i].done = done }
            }
        }
    }

    private func deleteReminder(_ r: Reminder) {
        Haptics.shared.setAside(t)
        sound { Sound.shared.reminderDelete() }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { reminders.removeAll { $0.id == r.id } }
        showUndo(UndoInfo(reminder: r, text: "Deleted · \(r.title)"))
    }

    private func saveReminder(_ r: Reminder) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            if let i = reminders.firstIndex(where: { $0.id == r.id }) { reminders[i] = r } else { reminders.append(r) }
        }
        if r.day != selectedDay { showUndo(UndoInfo(text: "Saved for \(r.day == 0 ? "today" : Week.names[r.day])")) }
    }

    /// Everything on today's board has an answer: the day is cleared and the streak goes up.
    private func dayCleared() {
        playAllClear()
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            startMoment(from: t.streakDays, to: t.streakDays + 1)
        }
    }

    private func burst(at p: CGPoint, big: Bool) {
        let b = Burst(origin: p, big: big)
        bursts.append(b)
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            bursts.removeAll { $0.id == b.id }
        }
    }

    /// Splits `amount` into `pieces` stars that fly from `from` (area coordinates) into the star chip.
    /// The count goes up as each one lands, with a tick and a rising note.
    private func sendStars(_ amount: Int, from: CGPoint, pieces: Int, delay: Double = 0.25) {
        guard !reduceMotion, starChip != .zero else {
            withAnimation(.snappy) { stars += amount }
            return
        }
        let global = CGPoint(x: areaFrame.minX + from.x, y: areaFrame.minY + from.y)
        var left = amount
        for i in 0..<pieces {
            let share = i == pieces - 1 ? left : amount / pieces
            left -= share
            let star = FlyingStar(from: CGPoint(x: global.x + .random(in: -24...24), y: global.y + .random(in: -24...24)),
                                  delay: delay + Double(i) * 0.06, lift: .random(in: 60...140))
            pendingShares[star.id] = (share, i)
            flying.append(star)
        }
    }

    private func land(_ star: FlyingStar) {
        if let (share, i) = pendingShares.removeValue(forKey: star.id) {
            withAnimation(.snappy(duration: 0.15)) { stars += share }
            starBoostAt = Date()
            Haptics.shared.starLand(t, i)
            sound { Sound.shared.starLand(i) }
        }
        flying.removeAll { $0.id == star.id }
    }

    private var flyingLayer: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(flying) { star in
                FlyingStarView(star: star, to: CGPoint(x: starChip.midX - 14, y: starChip.midY), duration: 0.55) { land(star) }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func celebrate(_ bubble: Bubble) {
        let bonus = bubble.kind == .promise && bubble.madeAhead ? bubble.stars / 2 : nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
            celebration = Celebration(friend: bubble.friend, bonus: bonus)
        }
        Task {
            if let bonus {
                try? await Task.sleep(for: .seconds(t.bonusDelay))
                Haptics.shared.keptBonus(t)
                sound { Sound.shared.bonus() }
                let center = CGPoint(x: areaFrame.width / 2, y: areaFrame.height * 0.42)
                if !reduceMotion { burst(at: center, big: true) }
                sendStars(bonus, from: CGPoint(x: areaFrame.width / 2, y: 40), pieces: 5, delay: 0.15)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
                    celebration?.secondBeat = true
                    celebration?.jumping = !reduceMotion
                }
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { celebration?.jumping = false }
                try? await Task.sleep(for: .seconds(1.0))
            } else {
                try? await Task.sleep(for: .seconds(1.1))
            }
            withAnimation(.easeInOut(duration: 0.4)) { celebration = nil }
            if selectedDay == 0 && todayLeft == 0 && !clearedToday {
                try? await Task.sleep(for: .seconds(0.3))
                checkCleared()
            }
        }
    }

    private func celebrationView(_ c: Celebration, _ size: CGSize) -> some View {
        ZStack {
            let hold = holdSize(size)
            Image(c.friend == "noah" ? "noah-happy" : "stand-\(c.friend)")
                .resizable().scaledToFit()
                .frame(height: hold.height * 0.58)
                .offset(y: c.jumping ? -t.jumpHeight : 0)
                .position(x: size.width / 2, y: hold.height * 0.66)
            if c.secondBeat, let bonus = c.bonus {
                HStack(spacing: 8) {
                    Image(systemName: "star.fill")
                    Text("Kept your word · +\(bonus)").font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(Color(red: 0.35, green: 0.23, blue: 0))
                .padding(.horizontal, 18).frame(height: 44)
                .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.97, green: 0.84, blue: 0.45), Color(red: 0.91, green: 0.69, blue: 0.29)],
                                                          startPoint: .leading, endPoint: .trailing)))
                .shadow(color: Palette.gold.opacity(0.5), radius: 14, y: 6)
                .position(x: size.width / 2, y: 30)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: All clear (F3)

    private func playAllClear() {
        let s = t.allClearSpeed
        Haptics.shared.allClear(t)
        sound { Sound.shared.allClear(speed: s) }
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.4)) { allClear = .settled }
            return
        }
        allClear = nil
        orbit = 0
        orbitRadius = 0
        withAnimation(.spring(response: 0.9 / s, dampingFraction: 0.7)) {
            allClear = .bloom
            orbitRadius = 96
        }
        // The faces start turning slowly as they bloom out.
        withAnimation(.easeIn(duration: 1.2 / s)) { orbit = .pi / 3 }
        Task {
            try? await Task.sleep(for: .seconds(1.2 / s))
            // Gather: they swirl faster, trembling a little.
            withAnimation(.linear(duration: 0.75 / s)) { shakeTravel += 18 }
            withAnimation(.easeIn(duration: 0.4 / s)) {
                shakeAmount = t.shakeDistance * 0.3
                orbit += 1.2 * .pi
                orbitRadius = 84
            }
            try? await Task.sleep(for: .seconds(0.4 / s))
            // Collapse: they spiral into the middle, fastest at the end, and vanish into the star.
            withAnimation(.easeIn(duration: 0.35 / s)) {
                allClear = .collapse
                shakeAmount = t.shakeDistance * 0.5
                orbit += 2.4 * .pi
                orbitRadius = 0
            }
            try? await Task.sleep(for: .seconds(0.35 / s))
            shakeAmount = 0
            withAnimation(.easeOut(duration: 0.25 / s)) { allClear = .blink }
            burst(at: CGPoint(x: areaFrame.width / 2, y: areaFrame.height * 0.4), big: true)
            withAnimation(.spring(response: 0.12, dampingFraction: 0.35)) { jolt = true }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { jolt = false }
            try? await Task.sleep(for: .seconds(max(0, 0.25 / s - 0.12)))
            withAnimation(.easeOut(duration: 0.4 / s)) { allClear = .settled }
        }
    }

    private func allClearView(_ phase: AllClearPhase, _ size: CGSize) -> some View {
        var seen = Set<String>()
        let faces = (doneFriends.isEmpty ? ["sam", "noah", "mom", "priya", "leo"] : doneFriends).filter { seen.insert($0).inserted }
        let center = CGPoint(x: size.width / 2, y: size.height * 0.4)
        return ZStack {
            ForEach(Array(faces.prefix(6).enumerated()), id: \.offset) { i, friend in
                let start = Double(i) / Double(max(faces.count, 1)) * 2 * .pi - .pi / 2
                Image("head-\(friend)")
                    .resizable().scaledToFill()
                    .frame(width: 58, height: 58)
                    .clipShape(Circle())
                    .background(Circle().fill(.white).padding(-3))
                    .scaleEffect(phase == .bloom ? 1 : 0.05)
                    .opacity(phase == .bloom || phase == .collapse ? 1 : 0)
                    .modifier(Orbit(angle: start + orbit, radius: orbitRadius))
                    .modifier(Shake(amount: shakeAmount, travel: shakeTravel + CGFloat(i) * 0.3))
                    .position(center)
            }
            Image(systemName: "star.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white)
                .shadow(color: Palette.gold, radius: 24)
                .scaleEffect(phase == .blink ? 1.5 : 0.01)
                .opacity(phase == .blink ? 1 : 0)
                .position(center)
            if phase == .settled && brokenToday {
                VStack(spacing: 6) {
                    Text("Nothing left for \(Week.names[0])")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text(t.passesLeft > 0
                         ? "A promise was called off, so \(Week.names[0]) isn't cleared.\nA pass covers it tonight: your streak stays at \(t.streakDays)."
                         : "A promise was called off, so \(Week.names[0]) isn't cleared.\nNo passes left: your streak starts over tonight.")
                        .font(.system(size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Palette.inkSoft)
                }
                .padding(.horizontal, 24)
                .position(center)
                .transition(.opacity)
            } else if phase == .settled {
                VStack(spacing: 6) {
                    Text("\(Week.names[0]) cleared")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text("Your streak is safe tonight.\(nextUp.map { "\nNext up: \($0)" } ?? "")")
                        .font(.system(size: 15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Palette.inkSoft)
                }
                .position(center)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Scrolling the strip (board section 23, Design A): weightless, with ends

    /// Swiping sideways moves between days: anywhere on the board when the bubbles sit still, and from the
    /// screen's edges when they scroll. The board follows the finger and gets stiff past the first and last day.
    private var spinGesture: some Gesture {
        // In screen points: the board moves under the finger, so its own coordinates would fight the drag.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { v in
                guard heldID == nil, menuFor == nil, celebration == nil, Date().timeIntervalSince(lastHoldEnd) > 0.3 else { return }
                // One rule: a sideways swipe moves you along. Bubbles that scroll go first; at their end the
                // same swipe goes on to the next day.
                let w = v.translation.width
                let atStart = sim.scroll <= sim.minScroll + 0.05
                let pastEnds = !usesGlobe || (w < 0 && atEnd) || (w > 0 && atStart)
                if paging || (!scrolling && pastEnds) {
                    if !paging {
                        // Clearly sideways, and a real distance, before it counts as changing day.
                        guard abs(w) > 22, abs(w) > abs(v.translation.height) * 1.6 else { return }
                        paging = true
                    }
                    let edge = (w > 0 && selectedDay == 0) || (w < 0 && selectedDay == Week.dates.count - 1)
                    // The board follows only part of the way, so it feels heavy; past the first and last day, barely.
                    dayShift = w * (edge ? 0.15 : t.pageFollow)
                    let past = !edge && abs(w) >= t.pageDistance
                    if past != pageArmed {
                        pageArmed = past
                        if past { Haptics.shared.overDrop(t); lastPageClick = Date() } else { Haptics.shared.offDrop(t) }
                    }
                    return
                }
                guard usesGlobe else { return }
                if !scrolling { scrolling = true; hintVisible = true; sim.dragBegan() }
                sim.dragChanged(-Double(v.translation.width) / t.spinDistance)
            }
            .onEnded { v in
                if paging {
                    paging = false
                    // Only past the line counts (a quick flick alone doesn't), so a day never changes by accident.
                    let step = pageArmed ? (v.translation.width < 0 ? 1 : -1) : 0
                    pageArmed = false
                    goToDay(selectedDay + step)
                    return
                }
                guard scrolling else { return }
                scrolling = false
                sim.dragEnded(velocity: -Double(v.velocity.width) / t.spinDistance)
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if !scrolling { hintVisible = false }
                }
            }
    }

    /// A quiet scroll hint instead of dots: a thin line that shows only while you scroll, then fades
    /// (the next bubble peeking in at the edge is what says there's more), and a small ↩ when you're
    /// away from the start.
    private var dots: some View {
        let n = max(strip.count, 1)
        let track: CGFloat = 64
        let thumb = track * CGFloat(min(4, n)) / CGFloat(n)
        let span = max(sim.maxScroll - sim.minScroll, 1)
        let progress = CGFloat(min(max((sim.scroll - sim.minScroll) / span, 0), 1))
        return HStack(spacing: 10) {
            if usesGlobe {
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.ink.opacity(0.12)).frame(width: track, height: 4)
                    Capsule().fill(Palette.ink.opacity(0.5)).frame(width: thumb, height: 4)
                        .offset(x: progress * (track - thumb))
                }
                .opacity(hintVisible ? 1 : 0)
                .animation(.easeOut(duration: hintVisible ? 0.15 : 0.6), value: hintVisible)
                // Back to the start only once you've reached the end.
                if atEnd {
                    Button { sim.glide(to: sim.minScroll) } label: {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 30, height: 30)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3), value: atEnd)
    }

    private var atEnd: Bool { sim.maxScroll > sim.minScroll && sim.scroll >= sim.maxScroll - 0.4
    }

    // MARK: Streak goes up (F7)

    /// Plays one streak moment on the flame, from the colour it had before the streak changed. `rumble` false when
    /// the full-screen moment already played it (the flame landing back in the chip).
    private func playStreak(_ kind: StreakBurst.Kind, from: FlameTier? = nil, rumble: Bool = true) {
        // The streak changing always rumbles, even with Reduce Motion on (the screen then just changes the number).
        if rumble {
            Haptics.shared.streak(t, milestone: kind == .milestone, saved: kind == .saved)
            sound { Sound.shared.streak(milestone: kind == .milestone, saved: kind == .saved) }
        }
        guard !reduceMotion else { return }
        let b = StreakBurst(kind: kind, from: from ?? FlameTier(days: t.streakDays), start: Date())
        streakBurst = b
        Task {
            try? await Task.sleep(for: .seconds(b.duration + 0.1))
            if streakBurst == b { streakBurst = nil }
        }
    }

    private func playStreakDemo(_ demo: StreakDemo) {
        let from = FlameTier(days: t.streakDays)
        switch demo {
        case .saved:
            playStreak(.saved)
        case .nextDay:
            withAnimation(.snappy) { t.streakDays += 1 }
            playStreak(Milestone.isMilestone(t.streakDays) ? .milestone : .newDay, from: from)
        case .nextMilestone:
            withAnimation(.snappy) { t.streakDays = Milestone.next(after: t.streakDays) }
            playStreak(.milestone, from: from)
        }
    }

    /// The streak goes up: full screen (RootView draws it), or with Reduce Motion only the number in the chip.
    /// Clearing the day after a miss keeps the streak, so the chip is no longer at risk.
    private func startMoment(from: Int, to: Int) {
        t.chipState = 0
        t.streakDays = from
        guard !reduceMotion else {
            withAnimation(.snappy) { t.streakDays = to }
            t.streakBest = max(t.streakBest, to)
            playStreak(Milestone.isMilestone(to) ? .milestone : .newDay)
            return
        }
        chrome.streakMoment = StreakMoment(from: from, to: to)
    }

    /// The flame is back in the chip: the number ticks up and the chip's flame gives a small hop.
    private func streakLanded(_ m: StreakMoment) {
        withAnimation(.snappy) { t.streakDays = m.to }
        t.streakBest = max(t.streakBest, m.to)
        Haptics.shared.streakLand(t)
        playStreak(.newDay, from: FlameTier(days: m.to), rumble: false)
    }

    private func playStreakLab(_ play: StreakPlay) {
        switch play {
        case .up:
            startMoment(from: t.streakDays, to: t.streakDays + 1)
        case .milestone(let m):
            startMoment(from: m - 1, to: m)
        case .lost:
            // The sheet comes over Today with the chip already at 0; the sheet shows what it was.
            let from = max(t.streakDays, 1)
            t.streakBest = max(t.streakBest, from)
            withAnimation(.snappy) {
                t.chipState = 0
                t.streakDays = 0
                t.perfectMonth = false
            }
            lostFrom = from
        case .ring:
            if t.streakDays == 0 || t.chipState == 3 { t.streakDays = max(t.streakDays, 12); t.chipState = 0 }
            t.perfectMonth = true
            ringStart = Date()
            guard !reduceMotion else { return }
            Haptics.shared.ringArrives(t)
            sound { Sound.shared.ringArrives() }
            Task {
                try? await Task.sleep(for: .seconds(2))
                ringStart = nil
            }
        }
    }

    /// For the recordings only: launched with `-streakDemo <name>`, a streak moment plays by itself
    /// (with `-streakDemoAutoTap YES` its tap comes by itself too).
    private func streakDemo() async {
        guard let demo = UserDefaults.standard.string(forKey: "streakDemo") else { return }
        // `-streakLooks "moment=1,lost=1"` picks the other variants for a recording.
        for pair in (UserDefaults.standard.string(forKey: "streakLooks") ?? "").split(separator: ",") {
            let kv = pair.split(separator: "=")
            guard kv.count == 2, let v = Int(kv[1]) else { continue }
            switch kv[0] {
            case "moment": t.momentLook = v
            case "left": t.warnLeftMinutes = v
            case "why": t.warnWhy = v
            case "grey": t.warnGrey = v == 1
            case "line": t.lineMode = LineMode(rawValue: v) ?? .mix
            case "kind": t.lineKind = CatchUpKind.allCases[v]
            case "ring": t.ringLook = v
            case "warn": t.warnLook = v
            case "lost": t.lostLook = v
            default: break
            }
        }
        try? await Task.sleep(for: .seconds(5))
        switch demo {
        case "warning": t.chipState = 1
        case "waiting": t.chipState = 2
        case "none": t.chipState = 3
        case "evening": t.evening = true
        case "ring": playStreakLab(.ring)
        case "up": playStreakLab(.up)
        case "lost": playStreakLab(.lost)
        case "lab": chrome.showStreakLab = true
        case "tuning": chrome.showTuning = true
        default:
            if demo.hasPrefix("milestone"), let m = Int(demo.dropFirst(9)) { playStreakLab(.milestone(m)) }
        }
    }

    /// The streak's one warning (F7, merged by Tim 2026-12-16): yesterday was missed (all day), or it's after 6pm
    /// with something on Today still open. From the streak panel, or the tuning panel's "after 6pm".
    private var streakWarning: StreakWarning? {
        let days = t.streakDays
        guard days > 0, t.chipState != 3, t.chipState != 2 else { return nil }
        let open = max(todayLeft, 1)
        if t.chipState == 1 {
            return StreakWarning(why: t.warnWhy == 0 ? .missedYesterday : .openTonight(open), days: days, minutesLeft: t.warnLeftMinutes)
        }
        guard (t.evening || t.late), todayLeft > 0 else { return nil }
        return StreakWarning(why: .openTonight(todayLeft), days: days, minutesLeft: t.late ? min(t.warnLeftMinutes, 120) : t.warnLeftMinutes)
    }

    /// "Waiting on yesterday" from the streak panel: yesterday really waits, so the "to answer" pill shows beside the
    /// chip (without opening the check-in over the panel). Leaving it settles it quietly again.
    private func chipStateChanged(to state: Int) {
        if state == 2 && toSettle.isEmpty {
            if let held = heldFromPanel {
                // Back to waiting: the same waiting day as before (the morning moves on only once).
                withAnimation(.snappy) { settleDay = held.day; toSettle = held.left }
            } else {
                nextMorning(openCheckIn: false)
                heldFromPanel = (settleDay, toSettle)
            }
        } else if state != 2, heldFromPanel != nil, !toSettle.isEmpty {
            withAnimation(.snappy) { toSettle = []; checkInPicks = [:] }
        }
    }

    /// The two days before today, by name: the ones a lost streak missed in a row.
    private var missedDays: [String] {
        let week = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let today = week.firstIndex(of: Week.names[0]) ?? 5
        return [week[(today + 5) % 7], week[(today + 6) % 7]]
    }

    /// Tapping the chip says what it means right now (the streak sheet itself is F7 task 11).
    private func streakChipTapped() {
        Haptics.shared.offDrop(t)
        let days = t.streakDays
        let text = t.chipState == 3 || days == 0 ? "Show up for someone today to start a streak"
            : streakWarning.map { "\($0.title) · \($0.detail.prefix(1).lowercased() + $0.detail.dropFirst())" }
            ?? (t.chipState == 2 || !toSettle.isEmpty ? "Answer yesterday to keep your \(days) days"
                : "\(days) days in a row · your best is \(max(t.streakBest, days))")
        showUndo(UndoInfo(text: text))
    }

    // MARK: The warning's words now and then (round 3)

    private var warnCycleKey: String {
        "\(streakWarning != nil)-\(t.warnLook)-\(streakWarning?.level.wind ?? false)"
    }

    /// The pill and the bubble show the warning's words for 5 seconds, then step away for 15, so they say what's
    /// wrong without sitting there all the time. In the last hour they come back more often.
    private func warnCycle() async {
        warnNow = false
        guard streakWarning != nil, t.warnLook == 0 || t.warnLook == 3 else { return }
        try? await Task.sleep(for: .seconds(0.8))
        while !Task.isCancelled {
            let wind = streakWarning?.level.wind ?? false
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { warnNow = true }
            try? await Task.sleep(for: .seconds(wind ? 6 : 5))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.3)) { warnNow = false }
            try? await Task.sleep(for: .seconds(wind ? 8 : 15))
        }
    }

    // MARK: Streak flicker (F7)

    private var flickerKey: String { "\(t.evening)-\(t.late)-\(t.flickerInterval)-\(t.lateFlickerInterval)" }

    private func flickerLoop() async {
        while !Task.isCancelled {
            let every = t.late ? t.lateFlickerInterval : t.flickerInterval
            try? await Task.sleep(for: .seconds(every))
            guard (t.evening || t.late), hasRiskyOpen, !reduceMotion, !Task.isCancelled else { continue }
            withAnimation(.easeOut(duration: 0.2)) { flameKick = true }
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(.easeIn(duration: 0.2)) { flameKick = false }
        }
    }

    // MARK: Undo, reset, frame rate

    private var warnPillShown: Bool {
        t.warnLook == 0 && warnNow && undo == nil && streakWarning != nil && t.streakDays > 0 && t.chipState != 3
            && selectedDay == 0 && heldID == nil
    }

    private var undoTab: some View {
        ZStack {
            // Yesterday's leftovers wait in one line at the top until they're settled (taking turns with the warning).
            if undo == nil && !toSettle.isEmpty && selectedDay == 0 && heldID == nil && !warnPillShown {
                HStack(spacing: 8) {
                    Image(systemName: "clock").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.label)
                    Text("\(settleDay) · \(toSettle.count) to answer by 8:40 PM").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Button("Answer") { showCheckIn = true }
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(Capsule().fill(Palette.ink))
                        .foregroundStyle(.white)
                }
                .padding(.leading, 14).padding(.trailing, 5).frame(height: 36)
                .glassEffect(.regular, in: Capsule())
                .transition(.opacity)
            }
            // The warning, look "Pill": its words now and then, in this slot, so nothing moves down.
            if warnPillShown, let w = streakWarning {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.warn)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(w.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.warn)
                        Text(w.detail).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.75))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 14).frame(height: 38)
                .glassEffect(.regular, in: Capsule())
                .overlay(Capsule().stroke(Palette.warn.opacity(0.35), lineWidth: 1))
                .onTapGesture { withAnimation(.easeOut(duration: 0.3)) { warnNow = false } }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let undo {
                let canUndo = !undo.bubbles.isEmpty || undo.reminder != nil
                HStack(spacing: 8) {
                    Text(undo.text).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let streak = undo.streak {
                        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 14)
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill").foregroundStyle(Palette.flame)
                            Text("\(streak)").font(.system(size: 13, weight: .bold))
                        }
                    }
                    if undo.stars > 0 {
                        Text("+\(undo.stars)").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.gold)
                    }
                    if canUndo {
                        // Undo, with the time left to undo as a thin ring that runs down round it.
                        Button("Undo") { undoLast() }
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().fill(.white))
                            .foregroundStyle(Palette.ink)
                            .overlay {
                                Capsule().inset(by: -2.5)
                                    .trim(from: 0, to: undoLeft)
                                    .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            }
                    }
                }
                .foregroundStyle(.white)
                .padding(.leading, 14).padding(.trailing, canUndo ? 6 : 14).frame(height: 34)
                .background(Capsule().fill(Palette.ink))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func showUndo(_ info: UndoInfo) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { undo = info }
        let id = info.id
        let time = info.bubbles.isEmpty && info.reminder == nil ? 3.5 : t.undoTime
        undoLeft = 1
        withAnimation(.linear(duration: time)) { undoLeft = 0 }
        Task {
            try? await Task.sleep(for: .seconds(time))
            if undo?.id == id { withAnimation(.easeOut(duration: 0.3)) { undo = nil } }
        }
    }

    private func undoLast() {
        guard let info = undo else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            for b in info.bubbles {
                leftToday.remove(b.id)
                week.removeAll { $0.id == b.id }
                week.append(b)
                if b.regular { skippedDays.remove(b.day) }
            }
            if let r = info.reminder {
                reminders.removeAll { $0.id == r.id }
                reminders.append(r)
            }
            stars -= info.stars
            undo = nil
            celebration = nil
            if !info.bubbles.isEmpty { allClear = nil }
        }
        if info.brokeToday, let b = info.bubbles.first {
            brokenToday = false
            Friend.pips[b.friend] = min((Friend.pips[b.friend] ?? 3) + 1, 5)
        }
        // Undoing the step that settled today takes it back (and the streak day, if it was cleared).
        if clearedToday && todayLeft > 0 {
            clearedToday = false
            if !brokenToday && !info.brokeToday { withAnimation(.snappy) { t.streakDays -= 1 } }
        }
        if let f = info.bubbles.first?.friend, info.stars > 0, let i = doneFriends.lastIndex(of: f) { doneFriends.remove(at: i) }
    }

    private func resetBubbles() {
        sim.teaseMore = true
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            Week.start = 0
            toSettle = []
            checkInPicks = [:]
            settleBroken = false
            week = Bubble.week
            todayStart = week.filter { $0.day == 0 }
            reminders = Reminder.week
            skippedDays = []
            leftToday = []
            if clearedToday && !brokenToday { t.streakDays -= 1 }
            clearedToday = false
            brokenToday = false
            Friend.pips = Friend.startPips
            selectedDay = 0
            dayShift = 0
            trayOpen = false
            stars = 45
            doneFriends = []
            allClear = nil
            celebration = nil
            undo = nil
            asks = [:]
        }
        sim.glide(to: sim.minScroll)
    }

    private var fpsBadge: some View {
        VStack {
            HStack {
                Spacer()
                Text("\(fps.fps) fps")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(fps.fps >= 58 ? Color.green : Color.red)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(.black.opacity(0.7)))
            }
            Spacer()
        }
        .padding(.trailing, 20)
        // Below the header's first row, so it never covers the bell.
        .padding(.top, 50)
        .allowsHitTesting(false)
    }
}

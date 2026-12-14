import NudgeUI
import SwiftUI

/// Today (spec F3): the header, the day strip, the bubbles scattered across the board, the reminders tray, the action
/// bar and the tabs. Bubbles come in the server's order (what it costs to leave them): four or fewer sit in a cluster,
/// the first in the biggest spot top left; five or more scroll sideways, the next one peeking in off the right edge.
struct TodayView: View {
    let date: String
    /// The open bubbles, in the server's order.
    let bubbles: [Bubble]
    /// Today's card in the strip: everyone on today, done bubbles included, with their counts (the server's).
    let todayFaces: [StripFace]
    let streak: Int
    let stars: Int
    let done: Int
    let total: Int
    let days: [StripDay]
    let reminders: (title: String, detail: String)
    /// Each bubble's friend's pips, by bubble id, from Friends: under their name while it's held. Empty until Friends
    /// has loaded.
    var pips: [String: Int] = [:]
    /// The tab bar's selection; HomeView's, so tapping Friends switches tabs (a constant in the sample).
    var tab: Binding<TabBar.Tab> = .constant(.today)
    var onSettings: () -> Void = {}
    /// Tapping a bubble, by its id; nil when there's nothing to open (the sample).
    var onOpen: ((String) -> Void)?
    /// Dropping a held bubble on an action, by its id; nil when there's nothing to do.
    var onDrop: ((String, HoldAction) -> Void)?
    /// The pill under the day strip, if one is showing, with its own id so each new one slides in afresh.
    var pill: (id: String, view: AnyView)?
    /// The done moment to play over the board (`TodayStore.moment`).
    var moment: TodayStore.Moment?
    /// Today's date, "2026-12-08": the all-clear moment plays once for it.
    var day = ""
    /// Times an answer given here took the last open bubble off Today (`TodayStore.clears`): only these play the
    /// all-clear moment, not a board read again with nothing left (a new day, another phone).
    var clears = 0
    /// Undos tapped (`TodayStore.undos`): the last bubble is on its way back, so the day isn't clear after all.
    var undos = 0

    /// Today's own space: where the done moment's stars burst and fly.
    static let space = "today"
    @State private var effects = DoneEffects()
    /// The last open bubble was answered just now, with Today showing (not opened already clear).
    @State private var justCleared = false
    /// A bubble is held (spec F6): the strip dims, and the tray and action bar give their space to the hold stage.
    @State private var holding = false
    /// The live action the held bubble is over: its words show at the top of the screen.
    @State private var holdOver: HoldAction?
    /// The reminders tray and action bar's height: the hold stage reaches down over them to the tab bar.
    @State private var trayHeight: CGFloat = 0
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Four or fewer: the board's spots, most prominent first, each bubble's centre on a 402 × 478 pt board (the final
    /// screens' scattered layout, never a row). Each bubble is as big as its words.
    private static let spots: [CGPoint] = [
        CGPoint(x: 100, y: 100), CGPoint(x: 258, y: 300), CGPoint(x: 88, y: 330), CGPoint(x: 300, y: 104),
    ]
    private static let board = CGSize(width: 402, height: 478)

    var body: some View {
        let ordered = bubbles
        VStack(spacing: 0) {
            TodayHeader(date: date, streak: streak, stars: stars, onSettings: onSettings).padding(.top, NudgeSpace.s)
            DayStrip(todayFaces: todayFaces, done: done, total: total, days: days)
                .opacity(holding ? NudgeMotion.Hold.stripDim : 1)
                .allowsHitTesting(!holding)
            GeometryReader { geo in
                // Fits the board to the space left, so shorter phones and larger text shrink it rather than cut it.
                let scale = min(geo.size.width / Self.board.width, geo.size.height / Self.board.height)
                let floating = FloatingBubbles(
                    bubbles: ordered, spots: Self.spots, board: Self.board, scale: scale, area: geo.size,
                    stage: HoldLayout.stage(area: geo.size, below: trayHeight + NudgeSpace.s), pips: pips,
                    onOpen: onOpen, onDrop: onDrop, moment: moment,
                    onMoment: { effects.play($0, at: $1, reduceMotion: reduceMotion) },
                    onOver: { holdOver = $0 },
                    onHolding: { held in
                        withAnimation(NudgeMotion.Hold.stageFade) { holding = held }
                        if held {
                            clipBelow = trayHeight + NudgeSpace.s
                            boardInFront = true
                        } else {
                            // Held again before it's home: stays in front.
                            withAnimation(NudgeMotion.Hold.clipReturn) {
                                clipBelow = 0
                            } completion: {
                                boardInFront = clipBelow > 0
                            }
                        }
                    },
                    hint: hintOn ? hintWords : nil, onScroll: { hintOn = false })
                floating
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .overlay {
                        if ordered.isEmpty {
                            AllClearView(day: day, faces: todayFaces, justCleared: justCleared)
                        }
                    }
                    // Centred under the strip, over the bubbles (the final frames' toast).
                    .overlay(alignment: .top) {
                        ZStack {
                            if let pill {
                                pill.view.padding(.horizontal, NudgeSpace.l).padding(.top, NudgeSpace.xs)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                                    .id(pill.id)
                            }
                        }
                        // Out of the way while a bubble is held, and back as it was (not sliding in again).
                        .opacity(holding ? 0 : 1)
                        .allowsHitTesting(!holding)
                        // Only the pill animates; the bubbles move on their own, frame by frame.
                        .animation(NudgeMotion.settle, value: pill?.id)
                    }
                    // While a bubble is held: "Drag onto an action", or "Let go: …", centred just under the day strip
                    // (Tim, 2026-12-13), where the pill above sits otherwise.
                    .overlay(alignment: .top) {
                        if holding {
                            LetGoBanner(over: holdOver).padding(.top, NudgeSpace.s)
                                .animation(
                                    reduceMotion ? NudgeMotion.Hold.stageFade : NudgeMotion.Hold.hoverSpring,
                                    value: holdOver
                                )
                                .allowsHitTesting(false)
                        }
                    }
            }
            // Bubbles never go under the tray; while one is held the stage reaches down over the hidden tray, and a
            // bubble let go there springs home over the tray, not under it.
            .clipShape(BoardClip(below: clipBelow))
            .zIndex(boardInFront ? 1 : 0)
            VStack(spacing: NudgeSpace.s) {
                VStack(spacing: NudgeSpace.s) {
                    ReminderTray(title: reminders.title, detail: reminders.detail)
                    ActionBar()
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    trayHeight = $0
                }
                .opacity(holding ? 0 : 1)
                .allowsHitTesting(!holding)
                TabBar(selection: tab)
            }
            .padding(.horizontal, NudgeSpace.m)
        }
        // When Today opens, and each time the app comes back to it (maybe on a new day): the hint, if one is due;
        // and when an empty board gets its first bubbles (another device added one).
        .task(id: [voiceOver, phase == .active, bubbles.isEmpty]) { await showHint() }
        .coordinateSpace(.named(Self.space))
        .onDisappear {
            effects.stop()
            // An all-clear cut short by leaving Today doesn't start again on coming back: only a new clear plays it.
            justCleared = false
        }
        // Undo takes the pill away, or another answer's replaces it: Kept your word's beat still waiting for it doesn't
        // play. (A beat starts a turn after its pill shows, so its own pill never stops it.)
        .onChange(of: pill?.id) { effects.stop() }
        .onChange(of: clears) { justCleared = true }
        .onChange(of: bubbles.isEmpty) { _, isEmpty in if !isEmpty { justCleared = false } }
        .onChange(of: undos) { justCleared = false }
        // Over everything, so the stars can fly from the board up to the header's stars chip.
        .overlayPreferenceValue(StarsChipAnchor.self) { chip in
            GeometryReader { proxy in
                DoneEffectsLayer(effects: effects, target: chip.map { CGPoint(x: proxy[$0].midX, y: proxy[$0].midY) })
            }
        }
        .nudgeSky()
    }

    /// The one-time hint's words, until it has done its job.
    private var hintWords: (systemImage: String, text: String)? {
        heldOnce ? nil : ("hand.tap", "Hold a bubble, then drag it to an action")
    }

    /// When Today opens, at most once a day and until it has done its job, the hint holds the line under the bubbles
    /// for `NudgeMotion.hintStays`, then fades (spec F3). With VoiceOver the bubbles name their actions instead, so no
    /// timed hint shows.
    private func showHint() async {
        let now = Date.now
        guard phase == .active, hintWords != nil, !voiceOver, !bubbles.isEmpty,
            BottomLine.hintDue(lastShown: Date(timeIntervalSince1970: hintShownAt), now: now)
        else { return }
        hintShownAt = now.timeIntervalSince1970
        hintOn = true
        try? await Task.sleep(for: NudgeMotion.hintStays)
        hintOn = false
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
        // A little room above the top too: only the bottom edge keeps bubbles off the tray; at the top a hard edge would
        // cut glows and shadows into a straight line.
        Path(
            CGRect(
                x: rect.minX, y: rect.minY - NudgeBoard.topBleed, width: rect.width,
                height: rect.height + NudgeBoard.topBleed + below))
    }
}

#if DEBUG
    /// Sample bubbles for looking at Today before F3 has real data (debug builds only, launch argument -today).
    extension TodayView {
        static var sample: TodayView {
            // In the server's order: promises, the birthday, the rhythm nudge that's due, then Nudge's other nudges. Stars at
            // the doubled values (specs/005-promises, decision 18): Text 10, Call and Play 40, a promise to yourself 10.
            var sample = TodayView(
                date: "Tue, Nov 24",
                bubbles: [
                    Bubble(
                        id: "basketball", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", stars: 40,
                        people: [.init(name: "Sam"), .init(name: "Priya Shah")]),
                    Bubble(
                        id: "run", kind: .promise, eyebrow: "Promise", title: "Go for a run", stars: 10, person: nil),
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
                todayFaces: [
                    StripFace(name: "Sam", count: 2), StripFace(name: "Mom"), StripFace(name: "Leo"),
                    StripFace(name: "Priya Shah"),
                ],
                streak: 41, stars: 45, done: 0, total: 6,
                days: [
                    StripDay(id: "wed", name: "Wed", faces: [StripFace(name: "Sam")]),
                    StripDay(id: "thu", name: "Thu", faces: [StripFace(name: "Priya Shah"), StripFace(name: "Mom")]),
                    StripDay(
                        id: "fri", name: "Fri",
                        faces: [StripFace(name: "Noah"), StripFace(name: "Leo"), StripFace(name: "Sam")]),
                ],
                reminders: ("2 reminders today", "Pick up Sam's jersey · Gym at 6 PM"),
                // A bubble can be held and dragged here, to look at the hold stage; a drop saves nothing.
                onDrop: { _, _ in })
            sample.pips = ["basketball": 3, "birthday": 5, "job": 3, "offer": 2, "photos": 3]
            return sample
        }
    }

    #Preview("Today, sample") { TodayView.sample }
#endif

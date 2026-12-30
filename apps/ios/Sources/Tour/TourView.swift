import NudgeUI
import SwiftUI

/// The tour of Today, on a practice Today that saves nothing (specs/019-first-setup, "Screen 10").
struct TourView: View {
    let onEnd: () -> Void
    @State private var tour = Tour()
    @State private var chrome = ChromeState()
    @State private var asking = false
    @State private var ticked = false
    /// Something in the practice reminders was tapped that only your own can do.
    @State private var tappedReminder = false
    /// The day it was opened on, so midnight doesn't start it over.
    @State private var today = NudgeDay.of(.now)
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        board
            .appFrame(
                chrome: chrome, speaking: nil, remindersLeft: ticked ? 0 : 1, tray: AnyView(tray),
                // The open tray brings its own words, and these would show over it. Never nil: the make chips would come
                // back, and they make nothing here.
                question: chrome.trayOpen
                    ? AnyView(EmptyView())
                    : AnyView(
                        TourCard(words, choices: tour.step == .end ? [.init("Done", isMain: true, action: onEnd)] : [])),
                onPromise: {}, onSend: { _ in }, onSoon: { _ in },
                // Always "handled", so the box for typing never opens here.
                reopenChat: {
                    asking = tour.step == .ask
                    return true
                },
                drawer: { Drawer(name: "You", initials: nil, streak: 0, stars: 0) { chrome.drawerOpen = false } }
            )
            .safeAreaInset(edge: .top, spacing: 0) { SetupPracticeBar(close: "Stop", onSky: true, onClose: onEnd) }
            .nudgeSky()
            // Its own: holding and swiping here must not use up the real Today's one-time hints.
            .defaultAppStorage(Self.practice)
            .onChange(of: chrome.tab) { chrome.select(.today) }
            .onChange(of: chrome.trayOpen) { _, open in if !open { tour.closedReminders() } }
            .task(id: words) {
                // VoiceOver drops what's said while a screen is still opening.
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                AccessibilityNotification.Announcement(words).post()
            }
            .onChange(of: trayWords) { AccessibilityNotification.Announcement(trayWords).post() }
            .nudgeSheet(
                isPresented: Binding {
                    asking
                } set: {
                    asking = $0
                    if !$0 { tour.asked() }
                }
            ) {
                NudgeSheet(title: "Ask me anything") {
                    VStack(alignment: .leading, spacing: NudgeSpace.l) {
                        YouSaid("How do I move a reminder?")
                        NudgeSaid(
                            "Open your reminders and tap its day, then pick a new one.",
                            fromAI: false)
                    }
                } footer: {
                    NudgeButton("Got it") {
                        asking = false
                        tour.asked()
                    }
                }
            }
    }

    private static let practice = UserDefaults(suiteName: "tour") ?? .standard

    private var words: String { tour.words(voiceOver: voiceOver) }

    private var trayWords: String {
        tappedReminder
            ? "That works on your own reminders. This one's only practice."
            : "This one's only practice too. Close it when you've had a look."
    }

    private var board: TodayView {
        let waiting = tour.showsBubble
        let dates = (1...3).map { LocalDay.adding($0, to: today) }
        var bubble = Bubble(
            id: "practice", kind: .justInTime, eyebrow: "Nudge", title: "Say hi to a friend", stars: 0, people: [])
        bubble.label = "Practice"
        return TodayView(
            date: TodayView.headerDate(today), bubbles: waiting ? [bubble] : [],
            // As on the real Today: Nudge's own idea counts only once it's promised or done, and skipped it's gone.
            todayFaces: waiting || tour.didIt ? [StripFace(name: "Friend", left: waiting ? 1 : 0)] : [],
            streak: 0, stars: 0, done: tour.didIt ? 1 : 0, total: tour.didIt || tour.promised ? 1 : 0,
            days: dates.map { StripDay(id: $0, name: LocalDay.words($0, .dateTime.weekday(.abbreviated)), faces: []) },
            nextDays: dates.map { ($0, []) },
            onOpen: { _ in tour.tappedBubble() }, onDrop: { tour.dropped(on: $1) },
            onDayShown: { shown in tour.showed(day: shown.flatMap(dates.firstIndex).map { $0 + 1 } ?? 0) },
            day: today, hints: false)
    }

    /// The tray covers Nudge's words, so it brings its own.
    private var tray: some View {
        VStack(spacing: NudgeSpace.s) {
            PromiseAskCard(trayWords, choices: [])
            ReminderTray(
                count: ticked ? 0 : 1, done: ticked ? 1 : 0, add: { tappedReminder = true },
                onClose: { chrome.trayOpen = false },
                rowsShown: 4
            ) {
                ReminderRow(
                    what: "Buy a birthday card", due: "For today", who: "Just me", person: nil, done: ticked,
                    tick: { ticked.toggle() }, open: { _ in tappedReminder = true }
                )
                .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.width > 60 { ticked = true } })
            }
        }
        // Any bigger, its title and hint leave the practice reminder no room on the smallest iPhone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Nudge standing on what it says, in the place of the make chips: the tour's words, and its offer on Today.
struct TourCard: View {
    let words: String
    let choices: [PromiseAskCard.Choice]
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ words: String, choices: [PromiseAskCard.Choice]) {
        self.words = words
        self.choices = choices
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The largest text needs the room.
            if !typeSize.isAccessibilitySize {
                NudgeFilm(.idle, height: 72).padding(.leading, NudgeSpace.l)
                    // Over the board: the bubble under it can still be held.
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            // It stops growing before it covers the bubble on the smallest iPhone.
            PromiseAskCard(words, choices: choices).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    /// "Want me to show you around?", once, on the first Today after the setup.
    static func offer(showMe: @escaping () -> Void, notNow: @escaping () -> Void) -> TourCard {
        TourCard(
            "Want me to show you around? It takes under a minute.",
            choices: [.init("Not now", action: notNow), .init("Show me", isMain: true, action: showMe)])
    }
}

#Preview("Tour") { TourView {} }
#Preview("Tour, dark") { TourView {}.preferredColorScheme(.dark) }

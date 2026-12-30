import Combine
import NudgeUI
import SwiftUI

/// Today with nothing on it yet (the empty Today in the final designs): nothing to do until Today has bubbles (F3).
/// "Add a friend" opens the Friends tab with the add-a-friend sheet.
struct EmptyTodayView: View {
    /// The pill's numbers, as on a full Today: what you earned stays when your last friend goes.
    var streak = 0
    var stars = 0
    var week: (stars: Int, limit: Int)?
    var flame: FlameState?
    var daysLate = 0
    /// Read again at midnight ("Tonight") and at 3 AM (the next day) while the app stays open.
    @State private var now = Date()
    /// ≡: opens the drawer.
    var onMenu: () -> Void = {}
    /// The pill in the header: opens the streak and stars page, as on a full Today.
    var onStreak: (StreakStarsSide) -> Void = { _ in }
    var onAddFriend: () -> Void = {}
    /// The app's frame (absent in the preview).
    @Environment(ChromeState.self) private var chrome: ChromeState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// On screen long enough for the scroll bar to flash.
    @State private var settled = false
    @Environment(LastUpdated.self) private var lastUpdated: LastUpdated?

    var body: some View {
        VStack(spacing: 0) {
            TodayHeader(
                streak: streak, stars: stars, week: week, onMenu: onMenu, onStreak: onStreak, flame: flame,
                daysLate: daysLate
            )
            .padding(.top, 2)
            .nudgeFadesUnderGlass()
            OfflineLine(lastUpdated?.line(for: .today), onSoftPage: false).nudgeFadesUnderGlass()
            if !typeSize.isAccessibilitySize { strip }
            GeometryReader { page in
                ScrollView {
                    VStack(spacing: 0) {
                        // So large, it would leave the words too little room, or none, if it stayed put.
                        if typeSize.isAccessibilitySize { strip }
                        Spacer()
                        words
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, minHeight: page.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(trigger: settled)
                .dissolvingEdges()
                // iOS's own flash, which shows only when there's more to scroll to. Its `onAppear` one comes before the
                // page is laid out, and never shows.
                .task {
                    try? await Task.sleep(for: .milliseconds(300))
                    settled = true
                }
            }
            // Room for the app frame's bottom, chips included.
            Color.clear.frame(height: chrome?.bottomHeight ?? NudgeChrome.bottomHeight)
        }
        .nudgeSky()
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in now = Date()
        }
        .task(id: now) {
            guard let end = NudgeDay.end(after: now) else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            if !Task.isCancelled { now = Date() }
        }
    }

    private var strip: some View {
        DayStrip(date: date, todayFaces: [], done: 0, total: 0, days: nextDays)
            .nudgeFadesUnderGlass()
    }

    private var words: some View {
        VStack(spacing: NudgeSpace.m) {
            Text("Who do you want to keep up with?").font(NudgeFont.heading)
                .foregroundStyle(NudgeColor.ink).multilineTextAlignment(.center)
            Text("Add a friend and Nudge tells you when it's time to catch up." + firstFriendStars)
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
            NudgeButton("Add a friend", systemImage: "person.badge.plus", kind: .soft, action: onAddFriend)
                .fixedSize()
                .padding(.top, NudgeSpace.s)
        }
        // The open box and the reminder tray sit right over these words, so they fade out behind them.
        .opacity(covered ? 0 : 1)
        .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: covered)
        .allowsHitTesting(!covered)
        .accessibilityHidden(true, isEnabled: covered)
        .nudgeFadesUnderGlass()
        .padding(.horizontal, typeSize >= .accessibility3 ? NudgeSpace.page : NudgeSpace.xxl * 2)
    }

    /// The 100 stars come once, and anyone who has had them has at least that many (specs/004-today, "The API").
    private var firstFriendStars: String {
        stars == 0 ? " Your first friend gives you 100 stars." : ""
    }

    /// The box for typing to Nudge, or the reminder tray, is open over Today.
    private var covered: Bool { chrome?.boxOpen == true || chrome?.trayOpen == true }

    private var date: String {
        NudgeDay.isPastMidnight(now) ? "Tonight" : TodayView.headerDate(NudgeDay.of(now))
    }

    /// The next three days, with no one on them yet.
    private var nextDays: [StripDay] {
        (1...3).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: offset, to: NudgeDay.date(at: now)).map { day in
                StripDay(id: "\(offset)", name: day.formatted(.dateTime.weekday(.abbreviated)), faces: [])
            }
        }
    }
}

#Preview("Empty Today") { EmptyTodayView() }

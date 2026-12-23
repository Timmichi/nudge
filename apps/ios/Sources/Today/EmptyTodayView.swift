import Combine
import NudgeUI
import SwiftUI

/// Today with nothing on it yet (the empty Today in the final designs): nothing to do until Today has bubbles (F3).
/// "Add a friend" opens the Friends tab with the add-a-friend sheet.
struct EmptyTodayView: View {
    /// Today's date; moves on at midnight while the app stays open.
    @State private var now = Date()
    /// ≡: opens the drawer.
    var onMenu: () -> Void = {}
    var onAddFriend: () -> Void = {}
    /// The app's frame (absent in the preview), told Today's small line for the header over the lists.
    @Environment(ChromeState.self) private var chrome: ChromeState?
    /// Today is the tab showing. While it's hidden the header says the list's small line, rolling over to it on a tab
    /// change and back, in step with the list's header (spec 009). Its own line changes only at midnight, so it always
    /// rolls.
    @Environment(\.tabShown) private var shown
    @Environment(\.listLine) private var listLine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            TodayHeader(date: shown ? ownLine : listLine ?? ownLine, streak: 0, stars: 0, onMenu: onMenu)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .padding(.top, 2)
            DayStrip(todayFaces: [], done: 0, total: 0, days: nextDays)
            Spacer()
            VStack(spacing: NudgeSpace.m) {
                Text("Who do you want to keep up with?").font(NudgeFont.heading)
                    .foregroundStyle(NudgeColor.ink).multilineTextAlignment(.center)
                Text("Add a friend and Nudge will put a few things to do for them here each day.")
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
                NudgeButton("Add a friend", systemImage: "person.badge.plus", kind: .soft, action: onAddFriend)
                    .fixedSize()
                    .padding(.top, NudgeSpace.s)
            }
            // The open box and the reminder tray sit right over these words, so they fade out behind them.
            .opacity(covered ? 0 : 1)
            .animation(NudgeMotion.chrome(reduceMotion: reduceMotion), value: covered)
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            .padding(.horizontal, NudgeSpace.xxl * 2)
            Spacer()
            // Room for the app frame's bottom, chips included.
            Color.clear.frame(height: chrome?.bottomHeight ?? NudgeChrome.bottomHeight)
        }
        .nudgeSky()
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in now = Date()
        }
        .onChange(of: ownLine, initial: true) { _, line in chrome?.todayLine = line }
    }

    /// The box for typing to Nudge, or the reminder tray, is open over Today.
    private var covered: Bool { chrome?.boxOpen == true || chrome?.trayOpen == true }

    private var ownLine: String { now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    /// The next three days, with no one on them yet.
    private var nextDays: [StripDay] {
        (1...3).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: offset, to: now).map { day in
                StripDay(id: "\(offset)", name: day.formatted(.dateTime.weekday(.abbreviated)), faces: [])
            }
        }
    }
}

#Preview("Empty Today") { EmptyTodayView() }

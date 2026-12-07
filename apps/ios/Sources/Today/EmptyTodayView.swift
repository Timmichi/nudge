import Combine
import NudgeUI
import SwiftUI

/// Today with nothing on it yet (the empty Today in the final designs): nothing to do until Today has bubbles (F3).
/// "Add a friend" opens the Friends tab with the add-a-friend sheet.
struct EmptyTodayView: View {
    /// Today's date; moves on at midnight while the app stays open.
    @State private var now = Date()
    @Binding var tab: TabBar.Tab
    var onSettings: () -> Void = {}
    var onAddFriend: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            TodayHeader(
                date: now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()), streak: 0, stars: 0,
                onSettings: onSettings
            )
            .padding(.top, NudgeSpace.s)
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
            .padding(.horizontal, NudgeSpace.xxl * 2)
            Spacer()
            VStack(spacing: NudgeSpace.s) {
                ActionBar()
                TabBar(selection: $tab)
            }
            .padding(.horizontal, NudgeSpace.m)
        }
        .background(NudgeColor.sky.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in now = Date()
        }
    }

    /// The next three days, with no one on them yet.
    private var nextDays: [StripDay] {
        (1...3).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: offset, to: now).map { day in
                StripDay(id: "\(offset)", name: day.formatted(.dateTime.weekday(.abbreviated)), faces: [])
            }
        }
    }
}

#Preview("Empty Today") { EmptyTodayView(tab: .constant(.today)) }

import Combine
import NudgeUI
import OpenAPIRuntime
import SwiftUI

/// Today with your real bubbles (specs/004-today): loads GET /v1/today each time HomeView has sent your time zone (on
/// opening and on coming to the front: the server's "today" is in that zone) and when the date changes. With no
/// friends yet it shows the empty Today. A failed reload keeps the board you can see; the next one tries again.
struct TodayScreen: View {
    let api: Client
    /// Bumped by HomeView to load again.
    let refresh: Int
    @Binding var tab: TabBar.Tab
    var onSettings: () -> Void = {}
    /// The empty Today's "Add a friend".
    var onAddFriend: () -> Void = {}
    @State private var result: TodayBoard.Result?
    /// Bumped here to load again (Try again, a new day).
    @State private var attempt = 0

    var body: some View {
        Group {
            switch result {
            case nil:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(NudgeColor.sky.ignoresSafeArea())
            case .loaded(let board) where !board.hasFriends:
                EmptyTodayView(tab: $tab, onSettings: onSettings, onAddFriend: onAddFriend)
            case .loaded(let board):
                TodayView(board: board, tab: $tab, onSettings: onSettings)
            case .failed:
                // Settings stays reachable, so a board that won't load never blocks signing out or deleting.
                VStack(spacing: NudgeSpace.m) {
                    Text("Couldn't reach Nudge.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    NudgeButton("Try again", kind: .outlined) {
                        result = nil
                        attempt += 1
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    Chip(systemImage: "gearshape", label: "Settings", action: onSettings).padding(NudgeSpace.page)
                }
                .background(NudgeColor.sky.ignoresSafeArea())
            }
        }
        .task(id: [attempt, refresh]) {
            let loaded = await TodayBoard.load(from: api)
            guard !Task.isCancelled else { return }
            if case .loaded = result, loaded == .failed { return }
            result = loaded
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in attempt += 1
        }
    }
}

extension TodayView {
    /// Today from the server's board. Faces are placeholders until friends have faces and ghosts (F2); the streak and
    /// stars read 0 until F7 counts them (question F: shown, not hidden).
    init(board: TodayBoard, tab: Binding<TabBar.Tab>, onSettings: @escaping () -> Void) {
        let today = board.days.first
        self.init(
            date: Self.headerDate(today?.date ?? ""),
            entries: (today?.open ?? []).map { item in
                Entry(
                    bubble: Bubble(
                        id: item.id, kind: item.kind, eyebrow: item.label, title: item.title, subline: item.line,
                        stars: item.stars, face: nil),
                    friend: item.friendID)
            },
            streak: 0, stars: 0, done: today?.done ?? 0,
            days: board.days.dropFirst().map { day in
                StripDay(id: day.date, name: day.name, faces: day.faces.map { StripFace(nil, count: $0.count) })
            },
            reminders: ("No reminders today", ""),
            tab: tab, onSettings: onSettings)
    }

    /// "2026-12-08" → "Tue, Dec 8", the date line above the title.
    static func headerDate(_ date: String) -> String {
        let parsed = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash)
        guard let day = try? parsed.parse(date) else { return date }
        // The date is a calendar day, not a moment: read and written in UTC so no time zone moves it.
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = .gmt
        style.locale = Locale(identifier: "en_US")
        return day.formatted(style)
    }
}

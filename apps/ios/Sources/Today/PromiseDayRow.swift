import NudgeUI
import SwiftUI

/// A rhythm nudge's PROMISE FOR row (specs/011-one-tap-promise; frame `Sheet/details · rhythm nudge`, DECIDED
/// 2026-12-15): Today, Tomorrow and the last day that keeps the rhythm, as tiles, then More… for the month. Nothing is
/// picked until a tap, and a tap promises it at once. Also the whole sheet when a rhythm nudge is dropped on Promise.
struct PromiseDayRow: View {
    let item: TodayBoard.Item
    let today: String
    /// The friend's rhythm due day; nil when no rhythm runs (then the next 7 days, as the server allows).
    let due: String?
    let store: TodayStore
    @State private var picked: String?
    @State private var calendarShown = false
    @State private var calendarDay: String?

    var body: some View {
        let days = PromiseDays(today: today, due: due)
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("Promise for").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            if calendarShown {
                DayPicker(
                    selection: Binding {
                        calendarDay ?? days.last
                    } set: {
                        calendarDay = $0
                    }, today: today, plans: [:])
                let day = calendarDay ?? days.last
                if day > days.last {
                    Text("Pick \(Self.words(days.last)) or earlier to keep your rhythm.")
                        .font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                }
                NudgeButton("Promise for \(Self.words(day))", systemImage: "calendar.badge.checkmark") {
                    promise(day)
                }
                .disabled(day > days.last || day < today)
            } else {
                DayTiles(
                    selection: Binding {
                        picked
                    } set: {
                        $0.map(promise)
                    },
                    days: days.tiles, style: .promise(today: today, due: days.due),
                    more: days.more ? { calendarShown = true } : nil)
            }
        }
    }

    private func promise(_ day: String) {
        picked = day
        store.sheet = nil
        Task { await store.promise(item, on: day, today: today) }
    }

    private static func words(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// The days a rhythm nudge can be promised for: today to its due day, or once overdue today to today plus 7 (the
/// server's `lastPromiseDay`). Tiles for today, tomorrow and the last day; More… when there are days between.
struct PromiseDays: Equatable {
    let tiles: [String]
    let last: String
    /// The due day, marked on its tile; nil once overdue.
    let due: String?
    let more: Bool

    init(today: String, due: String?) {
        let onTime = due.flatMap { $0 >= today ? $0 : nil }
        last = onTime ?? LocalDay.adding(7, to: today)
        self.due = onTime
        var tiles: [String] = []
        for day in [today, LocalDay.adding(1, to: today), last] where day <= last && !tiles.contains(day) {
            tiles.append(day)
        }
        self.tiles = tiles
        more = LocalDay.adding(tiles.count - 1, to: today) < last
    }
}

/// A rhythm nudge dropped on Promise: just its PROMISE FOR row, as on its sheet. It reads the bubble from the board,
/// so it closes by itself once the bubble is answered elsewhere.
struct PromiseDaySheet: View {
    let id: String
    let store: TodayStore
    let friends: FriendsStore

    var body: some View {
        if let today = store.board?.days.first, let item = today.open.first(where: { $0.id == id }),
            let nudge = item.nudge
        {
            let words = NudgeWords(item: item, nudge: nudge, friend: friend(item))
            NudgeSheet(eyebrow: words.eyebrow, eyebrowEnd: words.eyebrowEnd, title: item.title) {
                PromiseDayRow(
                    item: item, today: today.date, due: friend(item)?.rhythmDueOn ?? nudge.day, store: store)
            } footer: {
                NudgeButton("Cancel", kind: .quiet) { store.sheet = nil }
            }
        }
    }

    private func friend(_ item: TodayBoard.Item) -> FriendItem? {
        item.friends.first.flatMap { friend in friends.all.first { $0.id == friend.id } }
    }
}

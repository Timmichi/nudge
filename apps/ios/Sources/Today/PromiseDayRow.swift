import NudgeUI
import SwiftUI

/// "Or promise a day" on a due friend's sheet (specs/008-stars-streak, "Bubbles"; board "Tap the due bubble"): the next
/// four days as tiles, and any other from the calendar. A tap promises it at once. Also the whole sheet when "Catch up
/// with Leo" is dropped on Promise.
struct PromiseDayRow: View {
    let item: TodayBoard.Item
    let today: String
    let store: TodayStore
    var title = "Or promise a day"
    /// Off while the sheet rolls a new idea, so a promise never goes out with words about to change.
    var disabled = false
    @State private var picked: String?
    @State private var calendarShown = false
    @State private var calendarDay: String?
    @Environment(\.nudgeSheetExpanded) private var expanded

    /// Tomorrow and the three days after it.
    static func days(after today: String) -> [String] { (1...4).map { LocalDay.adding($0, to: today) } }

    var body: some View {
        SheetGroup(title) {
            if let late = item.promiseIsLate(on: today, pastMidnight: NudgeDay.isPastMidnight(.now)) {
                Text(late).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
            if calendarShown {
                let day = calendarDay ?? LocalDay.adding(1, to: today)
                DayPicker(
                    selection: Binding {
                        day
                    } set: {
                        calendarDay = $0
                    }, today: today, plans: [:])
                NudgeButton("Promise for \(Self.words(day))", systemImage: "calendar.badge.checkmark") {
                    promise(day)
                }
                .disabled(day < today)
                NudgeButton("Back to the days", kind: .quiet) { calendarShown = false }
            } else {
                DayGrid(Self.days(after: today), across: 4, picked: picked, pick: promise)
                NudgeButton("Another day", kind: .quiet) {
                    // Full height first, as Pick a new day does, so a six-week month doesn't move the arrows.
                    expanded?.wrappedValue = true
                    calendarShown = true
                }
            }
        }
        .disabled(disabled || picked != nil)
    }

    /// One promise per row: a second tap while the first is on its way does nothing.
    private func promise(_ day: String) {
        guard picked == nil else { return }
        picked = day
        store.promiseOrAsk(store.alreadyPromised(item, on: day)) { [store, item, today] in
            await store.promise(item, on: day, today: today)
        }
    }

    private static func words(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// "Catch up with Leo" dropped on Promise: the days alone, as on its sheet. It reads the bubble from the board, so it
/// closes by itself once the bubble is answered elsewhere.
struct PromiseDaySheet: View {
    let id: String
    let store: TodayStore
    let photos: ContactPhotos

    var body: some View {
        if let today = store.sheetBoard?.days.first, let item = today.open.first(where: { $0.id == id }),
            item.nudge != nil
        {
            let friend = item.friends.first
            NudgeSheet {
                FriendSheetTop(
                    item.sheetTitle,
                    detail: item.dueDetail(on: today.date, pastMidnight: NudgeDay.isPastMidnight(.now)),
                    name: friend?.shortName ?? "",
                    photo: photos.photo(for: friend?.contactId))
                PromiseDayRow(item: item, today: today.date, store: store, title: "Promise a day")
            } footer: {
                NudgeButton("Cancel", kind: .quiet) { store.sheet = nil }
            }
        }
    }
}

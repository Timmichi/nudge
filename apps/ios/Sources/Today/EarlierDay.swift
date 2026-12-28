import NudgeUI
import SwiftUI

/// Logging a catch-up on the day it happened (specs/008-stars-streak, "Logging an earlier day").
enum EarlierDay {
    /// The server takes today and the 6 days before.
    static let back = 6

    /// The days before `today`, newest first ("2026-12-30", "2026-12-29" …).
    static func before(_ today: String) -> [String] { (1...back).map { LocalDay.adding(-$0, to: today) } }

    /// Whether `day` was on time for a friend `late` days late today, and what it does to the flame. The number is said
    /// only when the phone can know it: this friend alone paused the flame, for today only, and any of these days puts
    /// their next due day after today. Otherwise the server counts.
    static func note(
        _ day: String, today: String, late: Int, rhythmDays: Int?, flame: Flame?, flameDays: Int
    ) -> (words: String, days: Int) {
        let due = LocalDay.adding(-late, to: today)
        guard day <= due else {
            let after = (1...late).first { LocalDay.adding($0, to: due) == day } ?? late
            return ("That’s \(TodayBoard.Item.late(after)), so it still counts as a miss.", flameDays)
        }
        guard flame?.state == .paused, flame?.late.count == 1, late == 1, let rhythmDays, rhythmDays > back else {
            return ("That’s on time. Save it and Nudge counts your flame again.", flameDays)
        }
        return ("That’s on time. Your flame goes to \(flameDays + 1).", flameDays + 1)
    }
}

/// "I did it earlier", from the due friend's sheet once they're late (board b2): the day, what you did, and Save.
struct EarlierDaySheet: View {
    let item: TodayBoard.Item
    let today: String
    let store: TodayStore
    let photos: ContactPhotos
    /// The friend as Friends has them; nil until it has loaded.
    let friend: FriendItem?
    /// nil is yesterday, the likeliest.
    @State private var picked: String?
    @State private var kind: CountsAs?

    var body: some View {
        let days = EarlierDay.before(today)
        let day = picked ?? days[0]
        NudgeSheet {
            CaughtUpPicks(
                name: friend?.initialsName ?? item.friends.first?.shortName ?? "",
                photo: photos.photo(for: item.friends.first?.contactId), days: days, across: 3, day: day, kind: $kind
            ) {
                picked = $0
            }
            if let late = item.daysLate {
                let note = EarlierDay.note(
                    day, today: today, late: late, rhythmDays: friend?.rhythmDays, flame: store.sheetBoard?.flame,
                    flameDays: store.sheetBoard?.streak ?? 0)
                FlameNote(note.words, days: note.days)
            }
        } footer: {
            NudgeButton(kind == nil ? "Pick what you did" : "Save") {
                guard let kind else { return }
                store.logOrAsk(item, as: kind, on: day) {
                    await store.caughtUp(item, by: kind, on: day)
                }
            }
            .disabled(kind == nil)
        }
    }
}

/// "I did it earlier", from a late promise's card: the day and Save, as what you did is on the promise already. A day up
/// to its own keeps the promise, so the miss goes.
struct EarlierPromiseSheet: View {
    let promise: PromiseItem
    let late: Int
    /// The days it can be done on, newest first.
    let days: [String]
    let today: String
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    let save: (String) -> Void
    /// nil is yesterday, the likeliest.
    @State private var picked: String?

    var body: some View {
        let day = picked ?? days[0]
        let first = promise.openFriends.first
        // No rhythm given: only the server knows where a kept promise puts the flame.
        let note = EarlierDay.note(
            day, today: today, late: late, rhythmDays: nil, flame: store.sheetBoard?.flame,
            flameDays: store.sheetBoard?.streak ?? 0)
        NudgeSheet {
            FriendSheetTop(
                CaughtUpPicks.title, detail: CaughtUpPicks.detail,
                name: friends.all.first { $0.id == first?.id }?.initialsName ?? first?.shortName ?? "",
                photo: photos.photo(for: first?.contactId))
            DayGrid(days, across: 3, picked: day) { picked = $0 }
            FlameNote(note.words, days: note.days)
        } footer: {
            NudgeButton("Save") { save(day) }
        }
    }
}

/// The day it happened and what you did, for both sheets that log a catch-up: this one, and We caught up on Friends.
struct CaughtUpPicks: View {
    let name: String
    let photo: Image?
    let days: [String]
    let across: Int
    let day: String
    @Binding var kind: CountsAs?
    let pick: (String) -> Void

    static let title = "When did you catch up?"
    static let detail = "It counts on the day it happened."

    var body: some View {
        FriendSheetTop(Self.title, detail: Self.detail, name: name, photo: photo)
        DayGrid(days, across: across, picked: day, pick: pick)
        SheetGroup("What did you do?") { WhatYouDid(stars: CountsAs.worth, picked: kind) { kind = $0 } }
    }
}

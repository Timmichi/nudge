import NudgeUI
import SwiftUI

/// What's coming up with one friend, by day (spec "A friend's page"). Nothing ahead, nothing shown.
struct FriendAhead: View {
    let name: String
    let days: [ComingUpDay]
    let photos: ContactPhotos
    let friend: FriendItem
    let opens: FriendPage.Opens

    var body: some View {
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("Coming up").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
                ForEach(days) { day in
                    Text(TodayView.headerDate(day.date)).font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(day.items) { promise($0) }
                    ForEach(day.reminders) { reminder in
                        ReminderAheadRow(
                            what: reminder.what, detail: "For \(name)", nextPing: ReminderWords.nextPing(reminder),
                            person: photos.person(friend), repeats: nil
                        ) { opens.reminder(reminder) }
                    }
                }
            }
        }
    }

    private func promise(_ item: ComingUpItem) -> some View {
        PromiseRow(
            title: item.title, detail: item.detail,
            people: item.friends.map {
                Bubble.Person(name: $0.name, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            }, repeats: nil, action: item.promise.map { promise in { opens.promise(promise) } })
    }
}

extension FriendPage {
    /// What a tap on the page opens over it.
    struct Opens {
        var promise: (PromiseItem) -> Void = { _ in }
        var reminder: (ReminderItem) -> Void = { _ in }
        var newPromise: (FriendItem) -> Void = { _ in }
        var newReminder: (FriendItem) -> Void = { _ in }
    }
}

extension FriendPage.Opens {
    /// Everything opens over the page, as Today's own sheets do.
    @MainActor init(over today: TodayStore) {
        self.init(
            promise: { today.sheet = .card(.edit($0)) }, reminder: { today.editFromComingUp($0) },
            newPromise: { friend in
                today.sheet = .card(
                    .new([.init(id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open")]))
            },
            newReminder: { today.newReminder(onToday: false, friendId: $0.id) })
    }
}

/// The words on a friend's page that depend on their birthday.
enum NudgesAbout {
    /// "Noah's birthday is Mar 4. Nudge suggests planning something a week before, and saying happy birthday on the
    /// day." nil without a birthday.
    static func birthdayLine(_ friend: FriendItem) -> String? {
        guard let birthday = friend.birthday else { return nil }
        // A leap year, so Feb 29 has a day to name; only the month and day are shown.
        let day = String(format: "2000-%02d-%02d", birthday.month, birthday.day)
        let words = LocalDay.words(day, .dateTime.month(.abbreviated).day())
        return
            "\(plainName(friend.name))'s birthday is \(words). Nudge suggests planning something a week before, and saying "
            + "happy birthday on the day."
    }
}

/// What makes the page read what happened with them again.
struct HistoryRead: Equatable {
    let isActive: Bool
    let friend: FriendItem
    let friendsRead: Int
}

/// What makes the page read what Nudge knows and their notes again.
struct NotesRead: Equatable {
    let list: NoteListStore.State?
    let friendsRead: Int
}

/// A choice on the friend's page still saving.
struct Pending<Value> {
    let value: Value
    let tap: Int
}

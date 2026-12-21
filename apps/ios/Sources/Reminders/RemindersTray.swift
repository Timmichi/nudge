import NudgeUI
import SwiftUI

/// Today's reminders tray (spec 4; tray frame "ReminderTray · open"), risen from the reminders button: each reminder
/// from its first ping's day until it's ticked or deleted, soonest first, with its friend's face (none for Just me), its
/// time or day, and a box to tick. Swipe right to tick, left to delete. "Still need it?" on a row 3 days late acts at
/// once. The + opens the reminder card.
struct RemindersTray: View {
    let store: TodayStore
    let photos: ContactPhotos
    /// A friend by id, for the row's face and "For Sam".
    let friend: (String) -> FriendItem?
    @Environment(ChromeState.self) private var chrome
    /// Notifications off: the tray says so, with Turn on (decision 7).
    @Environment(PushNotifications.self) private var push: PushNotifications?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reminders = store.board?.reminders ?? []
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        ReminderTray(
            count: reminders.count, notificationsOff: push?.allowed == false, turnOn: { push?.openSettings() },
            add: {
                close()
                store.newReminder(onToday: true)
            }, onClose: close
        ) {
            ForEach(reminders) { reminder in
                TrayRow(
                    reminder: reminder, today: today, friend: reminder.friendId.flatMap(friend), photos: photos,
                    store: store, closeTray: close
                )
                .transition(.opacity)
            }
        }
        .animation(NudgeMotion.settle, value: reminders.map(\.id))
    }

    private func close() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.trayOpen = false }
    }
}

/// One row, with its swipes. A tick shows the sage check for a moment before the row leaves. Tapped, its card opens
/// to change it; held, its menu (Make it a promise, Done, Edit, Delete).
private struct TrayRow: View {
    let reminder: ReminderItem
    let today: String
    let friend: FriendItem?
    let photos: ContactPhotos
    let store: TodayStore
    /// The tray goes down before a card opens over Today, as for its +.
    let closeTray: () -> Void
    @State private var ticked = false
    @State private var offset: CGFloat = 0

    /// How far a swipe goes before it acts.
    private static let far: CGFloat = 90

    var body: some View {
        ReminderRow(
            what: reminder.what, detail: detail,
            when: ReminderWords.when(reminder, today: today),
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            },
            late: reminder.daysLate.map { days in
                ReminderRow.Late(
                    days: days, newDay: { choice in Task { await store.newDay(reminder, choice) } },
                    delete: { Task { await store.delete(reminder) } })
            }, done: ticked, tick: tick
        )
        .contentShape(.rect)
        .onTapGesture(perform: edit)
        .contextMenu {
            ReminderRowMenu(
                makePromise: {
                    closeTray()
                    store.makePromise(from: reminder, friend: friend)
                }, done: tick, edit: edit, delete: { Task { await store.delete(reminder) } })
        }
        .offset(x: offset)
        // Alongside the tray's scrolling, so an up-and-down drag on a row still scrolls a long list.
        .simultaneousGesture(swipe)
        .accessibilityAction(named: "Edit", edit)
        .accessibilityAction(named: "Delete") { Task { await store.delete(reminder) } }
    }

    private func edit() {
        closeTray()
        store.editReminder(reminder)
    }

    /// "For Sam", "Just me", or nothing while its friend isn't loaded (never "Just me" for a friend's reminder).
    private var detail: String? {
        guard reminder.friendId != nil else { return "Just me" }
        return friend.map { "For \(plainName($0.name))" }
    }

    private func tick() {
        // Ticked already: its done is on its way, so a second tap or swipe sends nothing.
        guard !ticked, store.tick(reminder, pause: .milliseconds(450)) else { return }
        withAnimation(NudgeMotion.settle) { ticked = true }
    }

    /// Right ticks it, left deletes it; a short swipe springs back. Only a sideways drag: an up-and-down one scrolls.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { drag in
                if abs(drag.translation.width) > abs(drag.translation.height) { offset = drag.translation.width }
            }
            .onEnded { _ in
                let width = offset
                withAnimation(NudgeMotion.settle) { offset = 0 }
                if width > Self.far {
                    tick()
                } else if width < -Self.far, !ticked {
                    Task { await store.delete(reminder) }
                }
            }
    }
}

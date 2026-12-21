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
    /// The reminder whose details bubble is open; a tap anywhere else in the tray closes it.
    @State private var peeking: String?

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
                    store: store, peeking: peeking == reminder.id, closeTray: close
                ) {
                    peeking = reminder.id
                }
                // Its bubble over the rows under it.
                .zIndex(peeking == reminder.id ? 1 : 0)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .overlay {
            if peeking != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture { peeking = nil }
                    .accessibilityAddTraits(.isButton).accessibilityLabel("Close the details")
            }
        }
        .animation(NudgeMotion.Swipe.leave, value: reminders.map(\.id))
        // Its reminder gone (ticked or deleted elsewhere), or its details emptied: no bubble, and no catcher left.
        .onChange(of: reminders) { _, now in
            if let peeking, now.first(where: { $0.id == peeking })?.details.isEmpty != false { self.peeking = nil }
        }
    }

    private func close() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.trayOpen = false }
    }
}

/// One row, with its swipes, which feel like the motion prototype's (Tim, 2026-12-21): the row follows the finger over
/// sage (tick) or red (delete), with a click as it crosses the line. A tick shows the sage check for a moment before
/// the row leaves; a delete slides it out of its place. Tapped, its card opens to change it; held, its menu (Make it a
/// promise, Done, Edit, Delete).
private struct TrayRow: View {
    let reminder: ReminderItem
    let today: String
    let friend: FriendItem?
    let photos: ContactPhotos
    let store: TodayStore
    /// Its details bubble is open.
    let peeking: Bool
    /// The tray goes down before a card opens over Today, as for its +.
    let closeTray: () -> Void
    /// The note mark was tapped: its details bubble opens.
    let peek: () -> Void
    @State private var ticked = false
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// Whether this drag is sideways (a swipe) or up and down (a scroll), decided once as it starts.
    @State private var sideways: Bool?
    /// Past the line: letting go ticks or deletes it.
    @State private var armed = false
    /// A finger is on it. Goes false when iOS cancels a drag too (a scroll or the menu takes over), which skips
    /// `onEnded`, so the row still springs back.
    @GestureState private var dragging = false
    /// Deleted and sliding out: it takes no more taps or swipes.
    @State private var leaving = false

    private typealias Swipe = NudgeMotion.Swipe
    private var deleteAt: CGFloat { width * Swipe.deleteShare }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.field) }

    var body: some View {
        ReminderRow(
            what: reminder.what, glance: ReminderWords.glance(reminder, who: who, today: today),
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            },
            late: reminder.daysLate.map { days in
                ReminderRow.Late(
                    days: days, newDay: { choice in Task { await store.newDay(reminder, choice) } },
                    delete: { Task { await store.delete(reminder) } })
            }, done: ticked, tick: tick, peek: reminder.details.isEmpty ? nil : peek
        )
        .offset(x: offset)
        // Under the row and staying put as it slides, at the row's own size.
        .background { behind }
        // The row slides inside its own place, so it never goes past the tray's edge.
        .clipShape(shape)
        // Hanging under the row, its tail at the note mark, outside the row's clip.
        .overlay(alignment: .bottomLeading) {
            if peeking {
                ReminderDetailsPeek(details: reminder.details)
                    .alignmentGuide(.bottom) { $0[.top] - NudgeSpace.s }
                    .padding(.leading, friend == nil ? 32 : 68)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topLeading)))
            }
        }
        .animation(NudgeMotion.settle, value: peeking)
        .allowsHitTesting(!leaving)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .contentShape(.rect)
        .onTapGesture(perform: edit)
        .contextMenu {
            ReminderRowMenu(
                makePromise: {
                    closeTray()
                    store.makePromise(from: reminder, friend: friend)
                }, done: tick, edit: edit, delete: { Task { await store.delete(reminder) } })
        }
        // Alongside the tray's scrolling, so an up-and-down drag on a row still scrolls a long list.
        .simultaneousGesture(swipe)
        .onChange(of: dragging) { _, now in
            // Cancelled: `onEnded` never came, so the drag's state is still set.
            if !now && sideways != nil { settle() }
        }
        .accessibilityAction(named: "Edit", edit)
        .accessibilityAction(named: "Delete") { Task { await store.delete(reminder) } }
    }

    /// What the row uncovers as it slides: sage with a check to the right, red with a bin to the left. The icon pops
    /// once the row is past the line.
    private var behind: some View {
        HStack {
            Image(systemName: "checkmark").font(NudgeFont.body(17, .heavy, relativeTo: .body))
                .scaleEffect(offset > 0 && armed ? 1.25 : 0.9).opacity(offset > 0 ? 1 : 0)
            Spacer()
            Image(systemName: "trash.fill").font(NudgeFont.body(16, .bold, relativeTo: .callout))
                .scaleEffect(offset < 0 && armed ? 1.25 : 0.9).opacity(offset < 0 ? 1 : 0)
        }
        .foregroundStyle(NudgeColor.onFill)
        .padding(.horizontal, NudgeSpace.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(offset >= 0 ? NudgeColor.sage : NudgeColor.dangerFill, in: shape)
        .opacity(min(abs(offset) / Swipe.revealFull, 1))
        // Only the strip the row uncovers: the row's own fill is see-through.
        .mask(alignment: offset >= 0 ? .leading : .trailing) { Rectangle().frame(width: abs(offset)) }
        .animation(Swipe.pop, value: armed)
        .accessibilityHidden(true)
    }

    private func edit() {
        closeTray()
        store.editReminder(reminder)
    }

    /// "Sam", "Just me", or nothing while its friend isn't loaded (never "Just me" for a friend's reminder).
    private var who: String? {
        guard reminder.friendId != nil else { return "Just me" }
        return friend.map { plainName($0.name) }
    }

    private func tick() {
        // Ticked already: its done is on its way, so a second tap or swipe sends nothing.
        guard !ticked, store.tick(reminder, pause: .milliseconds(450)) else { return }
        // The prototype's light tap: a reminder earns no stars, so never the star's haptic.
        DoneHaptics.shared.play(.tick)
        withAnimation(Swipe.ticked) { ticked = true }
    }

    /// Right past the line ticks it, left past the line deletes it; short of it the row springs back. Only a sideways
    /// drag: an up-and-down one scrolls.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { drag in
                let move = drag.translation
                if sideways == nil { sideways = abs(move.width) > abs(move.height) * 1.2 }
                guard sideways == true else { return }
                // Some pull past the tick line, none towards delete.
                offset =
                    move.width > Swipe.completeAt
                    ? Swipe.completeAt + (move.width - Swipe.completeAt) * Swipe.pull : move.width
                let past = move.width > 0 ? move.width >= Swipe.completeAt : !ticked && -move.width >= deleteAt
                if past != armed {
                    armed = past
                    if past { DoneHaptics.shared.play(.click) }
                }
            }
            .onEnded { _ in
                let wasSideways = sideways == true
                let wasArmed = armed
                sideways = nil
                armed = false
                guard wasSideways else { return }
                if wasArmed && offset > 0 {
                    withAnimation(Swipe.ticked) { offset = 0 }
                    tick()
                } else if wasArmed && offset < 0 {
                    leave()
                } else {
                    withAnimation(Swipe.back) { offset = 0 }
                }
            }
    }

    /// Slides out of its place, then is deleted.
    private func leave() {
        leaving = true
        DoneHaptics.shared.play(.setAside)
        withAnimation(Swipe.out) { offset = -width }
        Task {
            try? await Task.sleep(for: Swipe.outTime)
            // Deleted, the row has left the tray. If the delete didn't go through, it comes back into its place.
            let deleted = await store.delete(reminder)
            guard !deleted else { return }
            leaving = false
            withAnimation(Swipe.back) { offset = 0 }
        }
    }

    /// A drag iOS cancelled: back into place, ready for the next one.
    private func settle() {
        sideways = nil
        armed = false
        guard !leaving else { return }
        withAnimation(Swipe.back) { offset = 0 }
    }
}

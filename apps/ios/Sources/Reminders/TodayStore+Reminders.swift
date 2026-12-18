import Foundation
import NudgeUI

/// Reminders on Today (specs/012-reminders): opening the reminder card, and the tray's answers. Each acts at once: the
/// row leaves the tray before the server answers, and comes back with "Couldn't save · Try again" if it can't be saved.
extension TodayStore {
    /// ＋ Reminder, or a friend's menu: the reminder card on the day ＋ Promise would start on (spec, "Smaller rules": a
    /// blank card starts on the day Today's strip shows, or today).
    func newReminder(onToday: Bool, friendId: String? = nil) {
        sheet = .reminder(friendId: friendId, day: startDay(onToday: onToday))
    }

    /// Made: the pill says so, and Today and Coming up read again so the tray has it.
    func reminderMade(_ reminder: ReminderItem) async {
        show(.note("Reminder set", detail: reminder.what))
        await load()
        if let afterSave { Task { await afterSave() } }
    }

    /// Ticked, or Done on "Still need it?" (spec 4): with a ping still to come it asks "Keep your reminder for Fri
    /// 9 AM?" first; else it's done, with Undo. Answers whether it's being done, so the row can show its tick for the
    /// `pause` before it leaves.
    @discardableResult
    func tick(_ reminder: ReminderItem, now: Date = .now, pause: Duration = .zero) -> Bool {
        if let ping = reminder.pingToCome(now: now) {
            sheet = .keepReminder(reminder, ping)
            return false
        }
        Task {
            if pause > .zero { try? await clock.sleep(for: pause) }
            await markDone(reminder)
        }
        return true
    }

    /// Mark it done: out of the tray, and no more pings.
    func markDone(_ reminder: ReminderItem) async {
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Reminder done", hiding: reminder.id) { [api] in
            await ReminderCalls.done(api, id: reminder.id, actionId: actionId)
        } then: { [weak self] _ in
            self?.show(.note("Done", detail: reminder.what), undo: Self.undo(reminder, actionId, since: started))
        }
    }

    /// New day on "Still need it?" (spec 5): one ping that day at 9 AM, or No day yet, out of the tray to Coming up.
    func newDay(_ reminder: ReminderItem, _ choice: ReminderNewDay) async {
        // Today's day, or the phone's if Today wasn't read since the day turned: never a day already gone.
        let today = max(board?.days.first?.date ?? "", NudgeDay.of(.now))
        let day = choice.day(from: today)
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Reminder new day", hiding: reminder.id) { [api] in
            await ReminderCalls.newDay(api, id: reminder.id, actionId: actionId, day: day)
        } then: { [weak self] _ in
            let title = day.map { "Moved to \(MoveCost.words($0, today: today))" } ?? "Moved to No day yet in Coming up"
            self?.show(.note(title, detail: reminder.what), undo: Self.undo(reminder, actionId, since: started))
        }
    }

    /// Delete, from a swipe or "Still need it?": 30 days in Recently deleted; Undo brings it back.
    func delete(_ reminder: ReminderItem) async {
        await save("Delete reminder", hiding: reminder.id) { [api] in
            await ReminderCalls.delete(api, id: reminder.id)
        } then: { [weak self] _ in
            self?.show(
                .note("Deleted", detail: "In Settings → Recently deleted for 30 days"),
                // The pill's own id: deleting it again after an Undo gets a new pill with its full 6 s.
                undo: Undo(bubbleId: reminder.id, changeId: UUID().uuidString, reminder: .delete))
        }
    }

    private static func undo(_ reminder: ReminderItem, _ actionId: String, since started: ContinuousClock.Instant)
        -> Undo?
    {
        var change = Self.undo(reminder.id, actionId, since: started)
        change?.reminder = .answer
        return change
    }
}

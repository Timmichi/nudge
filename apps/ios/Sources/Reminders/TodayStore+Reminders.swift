import Foundation

/// Reminders on Today (specs/012-reminders): opening the reminder card, and what happens once one is made.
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
}

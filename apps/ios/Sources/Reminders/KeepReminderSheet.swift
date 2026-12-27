import NudgeUI
import SwiftUI

/// Ticking a reminder with a ping still to come (spec 4, Tim 2026-12-16): the sheet says why it came up ("It still
/// pings you at 6 PM", Tim 2026-12-22). Mark it done leaves the tray and the ping won't come; Keep the ping changes
/// nothing, so it stays in the tray and that ping still comes. A promise done early asks nothing: its pings stop with
/// it (Tim, 2026-12-22).
struct KeepReminderSheet: View {
    let reminder: ReminderItem
    let ping: ReminderItem.Ping
    let store: TodayStore

    var body: some View {
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        NudgeSheet(
            eyebrow: reminder.what, title: "It still pings you \(Self.when(ping, today: today))",
            message: "Done already? Mark it done and the ping won't come."
        ) {
            NudgeButton("Mark it done", systemImage: "checkmark") {
                store.sheet = nil
                Task { await store.markDone(reminder) }
            }
            NudgeButton("Keep the ping", kind: .soft) { store.sheet = nil }
        }
    }

    /// The title's ending: "at 6 PM" today, "tomorrow at 9 AM", "Sat at 9 AM" in the week ahead, then "Mon Dec 28 at 9 AM".
    static func when(_ ping: ReminderItem.Ping, today: String) -> String {
        let time = PromiseItem.clock(ping.time)
        return ping.day == today ? "at \(time)" : "\(day(ping, today: today)) at \(time)"
    }

    /// "6 PM" today, "tomorrow at 9 AM", "Sat 9 AM" in the week ahead, then "Mon Dec 28 at 9 AM".
    static func words(_ ping: ReminderItem.Ping, today: String) -> String {
        let time = PromiseItem.clock(ping.time)
        if ping.day == today { return time }
        let day = day(ping, today: today)
        return ping.day <= LocalDay.adding(6, to: today) && day != "tomorrow" ? "\(day) \(time)" : "\(day) at \(time)"
    }

    /// The day of a ping after today: "tomorrow", "Sat" in the week ahead, then "Mon Dec 28".
    private static func day(_ ping: ReminderItem.Ping, today: String) -> String {
        let words = MoveCost.words(ping.day, today: today)
        guard words == "tomorrow", !ReminderWords.isTomorrow(ping, today: today) else { return words }
        return ReminderWords.dayWord(ping.day, today: today)
    }
}

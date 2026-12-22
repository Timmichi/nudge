import NudgeUI
import SwiftUI

/// Ticking a reminder with a ping still to come (spec 4, Tim 2026-12-16): the sheet says why it came up ("It still
/// pings you at 6 PM", Tim 2026-12-22). Mark it done leaves the tray and the ping won't come; Keep the ping changes
/// nothing, so it stays in the tray and that ping still comes. After a promise is done early, the same question about
/// its reminder (spec 7), with "Mark it done too".
struct KeepReminderSheet: View {
    let reminder: ReminderItem
    let ping: ReminderItem.Ping
    /// Its promise, just done: the question is about the promise's reminder.
    var promiseId: String?
    let store: TodayStore

    var body: some View {
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        NudgeSheet(
            eyebrow: reminder.what, title: "It still pings you \(Self.when(ping, today: today))",
            message: promiseId == nil
                ? "You ticked it before its ping. Mark it done and the ping won't come."
                : "You finished the promise before this ping. Mark it done too and the ping won't come."
        ) {
            NudgeButton(promiseId == nil ? "Mark it done" : "Mark it done too", systemImage: "checkmark") {
                store.sheet = nil
                Task {
                    if let promiseId {
                        await store.markDone(reminder, of: promiseId)
                    } else {
                        await store.markDone(reminder)
                    }
                }
            }
            NudgeButton("Keep the ping", kind: .soft) { store.sheet = nil }
        }
    }

    /// The title's ending: "at 6 PM" today, "tomorrow at 9 AM", "Sat at 9 AM" in the week ahead, then "Mon Dec 28 at 9 AM".
    /// A ping before 3 AM belongs to the Nudge day before, as in `words`.
    static func when(_ ping: ReminderItem.Ping, today: String) -> String {
        let time = PromiseItem.clock(ping.time)
        let nudgeDay = NudgeDay.of(ping: ping)
        if nudgeDay == today { return "at \(time)" }
        return "\(MoveCost.words(nudgeDay, today: today)) at \(time)"
    }

    /// "6 PM" today, "tomorrow at 9 AM", "Sat 9 AM" in the week ahead, then "Mon Dec 28 at 9 AM".
    static func words(_ ping: ReminderItem.Ping, today: String) -> String {
        let time = PromiseItem.clock(ping.time)
        // A ping before 3 AM belongs to the Nudge day before, as on the tray's row: Saturday 1 AM is Friday's.
        let nudgeDay = NudgeDay.of(ping: ping)
        if nudgeDay == today { return time }
        let day = MoveCost.words(nudgeDay, today: today)
        return nudgeDay <= LocalDay.adding(6, to: today) && day != "tomorrow" ? "\(day) \(time)" : "\(day) at \(time)"
    }
}

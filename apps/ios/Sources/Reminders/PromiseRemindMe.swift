import NudgeUI
import SwiftUI

/// A made promise's Remind me row (specs/012-reminders, spec 7; frame `Sheet/regular · remind me`): its switch, and
/// each ping still to come, tap to change, "+ Add another time". Each change goes at once, as the card's other fields
/// do; the row shows it before the server answers, and Today read again shows what was saved.
struct PromiseRemindMe: View {
    let reminder: ReminderItem
    let promise: PromiseItem
    let store: TodayStore
    /// Opens the ping page: a ping's place among `toCome`, or nil for "+ Add another time".
    let pick: (Int?) -> Void
    @Environment(PushNotifications.self) private var push: PushNotifications?
    /// Switched here, until the reminder read back says the same.
    @State private var switched: Bool?

    var body: some View {
        RemindMeRow(
            isOn: Binding {
                switched ?? reminder.on
            } set: { on in
                switched = on
                Task { await store.switchReminder(reminder, on: on, of: promise.id) }
            },
            pings: Self.toCome(reminder).map { ReminderWords.onPromise($0, day: promise.day, today: today) },
            notificationsOff: push?.allowed == false, changePing: pick, addPing: { pick(nil) },
            turnOn: { push?.openSettings() }
        )
        // Read back (or put back by a refusal): the saved switch shows.
        .onChange(of: reminder) { switched = nil }
    }

    private var today: String { store.board?.days.first?.date ?? NudgeDay.of(.now) }

    /// The pings the row shows: those not sent yet, soonest first.
    static func toCome(_ reminder: ReminderItem) -> [ReminderItem.Ping] { reminder.pings.filter { !$0.sent } }
}

extension TodayStore {
    /// Remind me switched on a promise's card: off keeps its pings and sends none; on again needs one still to come
    /// (refused with `no_ping`, and the pill says so).
    func switchReminder(_ reminder: ReminderItem, on: Bool, of promiseId: String) async {
        await save("Remind me", hiding: nil, bubble: "\(promiseId)/reminder") { [api] in
            await ReminderCalls.switchOn(api, id: reminder.id, on: on)
        } then: { _ in
        }
    }

    /// A ping changed, added or taken off on a promise's card: the pings still to come become `pings`.
    func changePings(_ reminder: ReminderItem, to pings: [ReminderItem.Ping], of promiseId: String) async {
        let fields = ReminderDraft(
            what: reminder.what, details: reminder.details, friendId: reminder.friendId, happensOn: reminder.happensOn,
            pings: pings)
        await save("Reminder times", hiding: nil, bubble: "\(promiseId)/reminder") { [api] in
            await ReminderCalls.change(api, reminder, to: fields)
        } then: { _ in
        }
    }
}

extension ReminderWords {
    /// A ping on a promise's Remind me row: "6 PM" on the promise's own day, else with its day ("Tomorrow 9 AM",
    /// "Thu 9 AM", "Sun, Mar 21 9 AM").
    static func onPromise(_ ping: ReminderItem.Ping, day: String, today: String) -> String {
        ping.day == day
            ? PromiseItem.clock(ping.time) : self.ping(ping, today: today).replacingOccurrences(of: " · ", with: " ")
    }
}

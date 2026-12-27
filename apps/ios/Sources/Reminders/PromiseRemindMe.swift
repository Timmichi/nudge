import NudgeUI
import SwiftUI

/// A made promise's Remind me row (specs/012-reminders, spec 7; frame `Sheet/regular · remind me`): its switch, and
/// each ping still to come, tap to change, "+ Add another time". Each change goes at once, as the card's other fields
/// do; the row shows it before the server answers, and Today read again shows what was saved.
struct PromiseRemindMe: View {
    let reminder: ReminderItem
    let promise: PromiseItem
    let store: TodayStore
    /// Opens the ping page.
    let pick: (Pick) -> Void
    /// The promise's day as its card shows it: a ping on it shows only its time.
    let day: String
    /// Keeps the switch with the card's other changes, on a date of a promise that repeats; nil saves it at once.
    var hold: ((Bool) -> Void)?
    @Environment(PushNotifications.self) private var push: PushNotifications?
    /// Switched here, until the server has answered.
    @State private var switched: Bool?

    /// What the ping page is for: the ping tapped (by value, as the list can change while the page is open), or a new
    /// one; `turnsOn` when the switch went on with no ping still to come, so the time picked comes first.
    struct Pick: Equatable {
        var ping: ReminderItem.Ping?
        var turnsOn = false
    }

    var body: some View {
        let toCome = Self.toCome(reminder)
        RemindMeRow(
            isOn: Binding {
                switched ?? reminder.on
            } set: { on in
                // Nothing still to come: the server would refuse it on (no_ping), so a time is picked first.
                if on, toCome.isEmpty { return pick(Pick(turnsOn: true)) }
                if let hold { return hold(on) }
                switched = on
                Task {
                    await store.switchReminder(reminder, on: on, of: promise.id)
                    // Saved, refused or not sent: the row shows the switch as it is now.
                    switched = nil
                }
            },
            pings: toCome.map { ReminderWords.onPromise($0, day: day, today: today) },
            notificationsOff: push?.allowed == false,
            changePing: { index in if toCome.indices.contains(index) { pick(Pick(ping: toCome[index])) } },
            addPing: { pick(Pick()) }, turnOn: { push?.openSettings() })
    }

    private var today: String { store.board?.days.first?.date ?? NudgeDay.of(.now) }

    /// The reminder the row shows: Today's copy while the promise is on Today (read again after every save, so never
    /// older); past Today's 7 days, what the card last saved, else the copy it opened with.
    static func shown(onToday: PromiseItem?, saved: ReminderItem?, opened: PromiseItem?) -> ReminderItem? {
        if let onToday { return onToday.reminder }
        return saved ?? opened?.reminder
    }

    /// The pings the row shows: those not sent yet, soonest first. Off the main thread too, for the rules in TimeOfDay.
    nonisolated static func toCome(_ reminder: ReminderItem) -> [ReminderItem.Ping] {
        reminder.pings.filter { !$0.sent }
    }

    /// The pings after the ping page: `old` (nil for a new one) taken out, `new` (nil when taken off) put in, each
    /// once, soonest first.
    static func pings(_ toCome: [ReminderItem.Ping], replacing old: ReminderItem.Ping?, with new: ReminderItem.Ping?)
        -> [ReminderItem.Ping]
    {
        let next = toCome.filter { $0 != old } + (new.map { [$0] } ?? [])
        return Array(Set(next)).sorted { ($0.day, $0.time) < ($1.day, $1.time) }
    }
}

extension TodayStore {
    /// Remind me switched on a promise's card: off keeps its pings and sends none; on again needs one still to come
    /// (refused with `no_ping`, and the pill says so). Answers the reminder as saved; nil when it wasn't.
    @discardableResult
    func switchReminder(_ reminder: ReminderItem, on: Bool, of promiseId: String) async -> ReminderItem? {
        var answer: ReminderItem?
        // Its own key: a ping change saved later never drops this one's Try again.
        await save("Remind me", hiding: nil, bubble: "\(promiseId)/reminder-on") { [api] in
            await ReminderCalls.switchOn(api, id: reminder.id, on: on)
        } then: { [weak self] in
            answer = $0
            self?.promiseReminders[promiseId] = $0
        }
        return answer
    }

    /// A ping changed, added or taken off on a promise's card: the pings still to come become `pings`. Answers the
    /// reminder as saved; nil when it wasn't.
    @discardableResult
    func changePings(_ reminder: ReminderItem, to pings: [ReminderItem.Ping], of promiseId: String) async
        -> ReminderItem?
    {
        let fields = ReminderDraft(
            what: reminder.what, details: reminder.details, friendId: reminder.friendId, happensOn: reminder.happensOn,
            pings: pings)
        var answer: ReminderItem?
        await save("Reminder times", hiding: nil, bubble: "\(promiseId)/reminder-pings") { [api] in
            await ReminderCalls.change(api, reminder, to: fields)
        } then: { [weak self] in
            answer = $0
            self?.promiseReminders[promiseId] = $0
        }
        return answer
    }
}

extension PromiseRemindMe {
    /// After a move (spec 7): where its reminder's next ping went ("Sat 6 PM"), and the pings still to come from
    /// before, to put back. nil while the server hasn't moved them yet, when switched off, or when every old time has
    /// passed.
    static func moved(from before: [ReminderItem.Ping], to reminder: ReminderItem, today: String, now: Date)
        -> (to: String, back: [ReminderItem.Ping])?
    {
        let after = toCome(reminder)
        let back = before.filter { ping in ReminderWords.moment(ping).map { $0 > now } ?? false }
        guard reminder.on, after != before, let next = after.first, !back.isEmpty else { return nil }
        return (KeepReminderSheet.words(next, today: today), back)
    }
}

extension ReminderWords {
    /// A ping on a promise's Remind me row: "6 PM" on the promise's own day, else with its day ("Tomorrow 9 AM",
    /// "Thu 9 AM", "Sun, Mar 21 9 AM", "Tue, Dec 29 at 9 AM" for a promise on another Tuesday).
    static func onPromise(_ ping: ReminderItem.Ping, day: String, today: String) -> String {
        if ping.day == day { return PromiseItem.clock(ping.time) }
        return onSameWeekday(ping, as: day, today: today)
            ?? self.ping(ping, today: today).replacingOccurrences(of: " · ", with: " ")
    }

    /// "Tue, Dec 29 at 9 AM": a ping on the same weekday as a promise on `day` but another date always has its date, as
    /// "Tue" reads as the promise's own day. nil for any other ping, and for one today or tomorrow, which says so.
    static func onSameWeekday(_ ping: ReminderItem.Ping, as day: String, today: String) -> String? {
        let weekday = { LocalDay.words($0, .dateTime.weekday(.abbreviated)) }
        guard ping.day != day, weekday(ping.day) == weekday(day), ping.day != today, !isTomorrow(ping, today: today)
        else { return nil }
        return "\(happens(ping.day)) at \(PromiseItem.clock(ping.time))"
    }
}

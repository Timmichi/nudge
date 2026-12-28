import Foundation
import NudgeUI

/// Remind me as changed on the card of a repeating promise's date (specs/016-repeats, rule 11): it waits with the
/// card's other changes until the question says for which dates. Any other promise's card saves each at once.
struct RemindChange: Equatable, Sendable {
    /// When a promise is, for its pings to move with.
    struct When: Equatable, Sendable {
        var day: String
        var time: String?

        init(_ fields: PromiseCalls.Fields) { (day, time) = (fields.day, fields.time) }
    }

    /// Its switch, when that changed, and always with pings picked: they're kept as you left the switch.
    var on: Bool?
    /// All its pings, sent ones too, once one was changed, added or taken off: exactly as picked, for the day and time
    /// the card had then. A later one moves them (`moved`).
    var pings: [ReminderItem.Ping]?
    private(set) var pickedFor: When?

    init(pings: [ReminderItem.Ping]? = nil) { self.pings = pings }

    /// From `reminder` to the card's switch and its pings still to come, as `shown`; empty when that's how it was.
    init(
        _ reminder: ReminderItem, on: Bool, toCome: [ReminderItem.Ping], from before: PromiseCalls.Fields,
        to after: PromiseCalls.Fields, now: Date = .now
    ) {
        let own = RemindChange().shown(on: reminder, from: before, to: after, now: now)
        let picked = toCome != PromiseRemindMe.toCome(own)
        if picked || on != own.on { self.on = on }
        if picked { (pings, pickedFor) = (reminder.pings.filter(\.sent) + toCome, When(after)) }
    }

    /// Its switch alone: its pings stay as they are, so "an hour from now" on today's date is never saved as picked.
    mutating func turn(
        on: Bool, _ reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields,
        now: Date = .now
    ) {
        let own = RemindChange().shown(on: reminder, from: before, to: after, now: now)
        self.on = pings == nil && on == own.on ? nil : on
    }

    /// The reminder as the card shows it, once the promise has the card's day and time: a ping then past is gone.
    func shown(
        on reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields, now: Date = .now
    ) -> ReminderItem {
        // Its time first, then its day, as they're saved (`changeDate`).
        var sameDay = after
        sameDay.day = before.day
        var changed = TimeOfDay.moved(reminder, through: [before, sameDay, after], now: now)
        if let pings = pings(for: after) { (changed.pings, changed.on) = (pings, reminder.on) }
        changed.pings.removeAll { !$0.sent && !TimeOfDay.isAfter($0, now) }
        changed.on = on ?? changed.on
        return changed
    }

    /// The pings picked, moved to the promise's day and time in `fields`; nil when none were.
    func pings(for fields: PromiseCalls.Fields) -> [ReminderItem.Ping]? {
        guard let pings, let pickedFor else { return pings }
        return Self.moved(pings, from: pickedFor, to: When(fields))
    }

    /// Pings still to come as they go with a new day or time, as the server moves them (rules/reminders.ts,
    /// `shiftPings`): by its days, and by its minutes when it had a time and has one now.
    static func moved(_ pings: [ReminderItem.Ping], from before: When, to after: When) -> [ReminderItem.Ping] {
        let days = ReminderCardPings.daysBefore(.init(day: before.day, time: ""), day: after.day)
        let times = [before.time, after.time].compactMap { $0.map { minutes($0) + (isNight($0) ? 1440 : 0) } }
        let later = times.count == 2 ? times[1] - times[0] : 0
        return pings.map { ping in
            guard !ping.sent, days != 0 || later != 0 else { return ping }
            // Two days on, so it's never below 0.
            let total = minutes(ping.time) + later + 2 * 1440
            return .init(
                day: LocalDay.adding(days + total / 1440 - 2, to: ping.day),
                time: String(format: "%02d:%02d", total % 1440 / 60, total % 60))
        }
    }

    private static func minutes(_ time: String) -> Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    /// Before 3 AM: it belongs to the day before, as on the server.
    private static func isNight(_ time: String) -> Bool { minutes(time) < BottomLine.dayStartsAtHour * 60 }

    /// The days a ping at `time` can be on for a repeat to keep it, with its date on `day`: from 7 days before to the day
    /// itself. Before 3 AM is still the night before, so then each is a day later on the calendar.
    static func days(for day: String, at time: String) -> ClosedRange<String> {
        let last = isNight(time) ? LocalDay.adding(1, to: day) : day
        return LocalDay.adding(-7, to: last)...last
    }

    /// The pings as a repeat keeps them, counted from its date on `day`. nil when one isn't from 7 days before to the
    /// day itself, all a repeat can hold: then they're all this date's own.
    func forEveryDate(_ day: String) -> [RegularCalls.Ping]? {
        guard let pings else { return nil }
        let counted = pings.map { ping in
            RegularCalls.Ping(
                daysBefore: ReminderCardPings.daysBefore(ping, day: day) + (Self.isNight(ping.time) ? 1 : 0),
                time: ping.time)
        }
        return counted.allSatisfy { (0...7).contains($0.daysBefore) } ? counted : nil
    }
}

extension PromiseCalls.Fields {
    /// Whether its reminder starts on: with a time or a part of the day.
    var remindsByDefault: Bool { NewReminder.startsOn(time: time, partOfDay: partOfDay, picked: nil) }

    /// These changes without what is always this date's own: a new day, and a Remind me with a ping a repeat can't hold.
    func forEveryDate(from before: Self) -> Self {
        var every = self
        every.day = before.day
        if remindsTooEarly(from: before) { every.remind = RemindChange() }
        return every
    }

    /// A ping was picked that a repeat can't hold: more than 7 days before its date, or after it.
    func remindsTooEarly(from before: Self) -> Bool {
        remind.pings != nil && pingsForEveryDate(from: before) == nil
    }

    /// The pings picked, as the repeat keeps them, counted from this date's day before the change; nil when none were,
    /// or when it can't hold them. The old time of day's own ping, sent already, isn't one you picked for the new one, unless both have it.
    func pingsForEveryDate(from before: Self) -> [RegularCalls.Ping]? {
        var here = self
        here.day = before.day
        let old = TimeOfDay.usual(before).filter { !TimeOfDay.has(TimeOfDay.usual(here), $0) }
        let picked = remind.pings(for: here)?.filter { ping in !(ping.sent && TimeOfDay.has(old, ping)) }
        return RemindChange(pings: picked).forEveryDate(before.day)
    }
}

extension TodayStore {
    /// One date's own Remind me: its pings, then its switch, which can't go on with no ping still to come.
    func changeReminder(of id: String, to change: RemindChange, _ opened: ReminderItem?) async -> InPlaceEdits.Outcome {
        guard change != RemindChange(), var reminder = promiseReminders[id] ?? opened else {
            return .saved(changeId: nil)
        }
        // A new time or day has moved the ones it had, so what's picked always goes.
        reminder.pings = []
        let answer = await Saving.send("Remind me", pause: retryPause, clock: clock) { [api, reminder] in
            if let pings = change.pings {
                let fields = ReminderDraft(
                    what: reminder.what, details: reminder.details, friendId: reminder.friendId,
                    happensOn: reminder.happensOn, pings: pings)
                let answer = await ReminderCalls.change(api, reminder, to: fields)
                // A new time may have switched it, so what's saved says whether yours is still to go. With every ping
                // gone by, there's none to switch on.
                guard case .saved(let saved) = answer, let on = change.on, on != saved.on,
                    !on || !PromiseRemindMe.toCome(saved).isEmpty
                else { return answer }
            }
            return await ReminderCalls.switchOn(api, id: reminder.id, on: change.on ?? reminder.on)
        }
        if case .saved(let saved) = answer { promiseReminders[id] = saved }
        await readAgain(after: answer)
        return Self.outcome(answer)
    }
}

import Foundation
import NudgeUI

/// Remind me as changed on the card of a repeating promise's date (specs/016-repeats, rule 11): it waits with the
/// card's other changes until the question says for which dates. Any other promise's card saves each at once.
struct RemindChange: Equatable, Sendable {
    /// Its switch, when that changed.
    var on: Bool?
    /// All its pings, sent ones too, once one was changed, added or taken off: for the day and time the promise had when
    /// its card opened. A new day or time moves them (`moved`).
    var pings: [ReminderItem.Ping]?

    init(pings: [ReminderItem.Ping]? = nil) { self.pings = pings }

    /// From `reminder` to the card's switch and its pings still to come, as `shown`; empty when that's how it was.
    init(
        _ reminder: ReminderItem, on: Bool, toCome: [ReminderItem.Ping], from before: PromiseCalls.Fields,
        to after: PromiseCalls.Fields
    ) {
        let own = RemindChange().shown(on: reminder, from: before, to: after)
        if on != own.on { self.on = on }
        if toCome != PromiseRemindMe.toCome(own) {
            pings = reminder.pings.filter(\.sent) + Self.moved(toCome, from: after, to: before)
        }
    }

    /// The reminder as the card shows it, once the promise has the card's day and time: a ping then past is gone.
    func shown(on reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields)
        -> ReminderItem
    {
        var changed = reminder
        changed.pings = Self.moved(pings ?? reminder.pings, from: before, to: after)
            .filter { $0.sent || (ReminderWords.moment($0).map { $0 > .now } ?? true) }
        let follows = !Self.alike(before, after) && Self.isUsual(reminder.pings, for: before)
        if follows, pings == nil, PromiseRemindMe.toCome(changed).isEmpty {
            changed.pings += TimeOfDay.late(after, now: .now)
        }
        // The switch follows the time of day too, unless you had switched it.
        changed.on = on ?? (follows && reminder.on == before.remindsByDefault ? after.remindsByDefault : reminder.on)
        return changed
    }

    /// Pings still to come as they go with a new day or time, as the server moves them (rules/reminders.ts,
    /// `shiftPings`): by its days, and by its minutes when it had a time and has one now. One that changes between a time,
    /// a part of the day and neither, or to another part, gets the default ping for that instead, unless you picked its
    /// pings yourself: those only go with its days. Both ways round, so what's picked on the card can be counted back to how
    /// the promise was.
    static func moved(_ pings: [ReminderItem.Ping], from before: PromiseCalls.Fields, to after: PromiseCalls.Fields)
        -> [ReminderItem.Ping]
    {
        let days = ReminderCardPings.daysBefore(.init(day: before.day, time: ""), day: after.day)
        guard alike(before, after) else {
            let (old, new) = (TimeOfDay.usual(before), TimeOfDay.usual(after))
            let sent = pings.filter(\.sent)
            if isUsual(pings, for: before) { return sent + new }
            if isUsual(pings, for: after) { return sent + old }
            // Yours: they go with a new day, at the time you picked.
            return pings.map {
                $0.sent ? $0 : .init(day: LocalDay.adding(days, to: $0.day), time: $0.time)
            }
        }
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

    /// Both at a time, both for the same part of the day, or neither.
    private static func alike(_ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) -> Bool {
        (before.time == nil) == (after.time == nil) && before.partOfDay == after.partOfDay
    }

    /// Nobody picked these pings: they're the default for `fields`. With none left to come, the sent ones say so.
    private static func isUsual(_ pings: [ReminderItem.Ping], for fields: PromiseCalls.Fields) -> Bool {
        let toCome = pings.filter { !$0.sent }
        let usual = TimeOfDay.usual(fields)
        return (toCome.isEmpty ? pings : toCome).allSatisfy { ping in
            usual.contains { $0.day == ping.day && $0.time == ping.time }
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

    /// These changes without what is always this date's own: a new day, and pings a repeat can't hold.
    func forEveryDate(from before: Self) -> Self {
        var every = self
        every.day = before.day
        if pingsForEveryDate(from: before) == nil { every.remind.pings = nil }
        return every
    }

    /// A ping was picked that a repeat can't hold: more than 7 days before its date, or after it.
    func remindsTooEarly(from before: Self) -> Bool {
        remind.pings != nil && pingsForEveryDate(from: before) == nil
    }

    /// The pings picked, as the repeat keeps them; nil when none were, or when it can't hold them.
    func pingsForEveryDate(from before: Self) -> [RegularCalls.Ping]? {
        RemindChange(pings: remind.pings.map { RemindChange.moved($0, from: before, to: self) }).forEveryDate(day)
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

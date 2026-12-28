import Foundation
import NudgeUI

extension DayPart {
    /// When it reminds you ("17:00"), as the server has it (rules/part-of-day.ts).
    var remindsAt: String {
        switch self {
        case .morning: "09:00"
        case .afternoon: "13:00"
        case .evening: "17:00"
        }
    }
}

/// The rules of a promise's "Time of day" question that need no server (specs/012-reminders, point 7 and "Smaller
/// rules"). When it reminds you is the server's to say.
enum TimeOfDay {
    /// The parts of `day` that are over, which can't be picked: today's Morning from noon, its Afternoon from 5 PM. Its
    /// Evening lasts until the day ends at 3 AM. `today` is Nudge's day, which `now`'s clock is on until then.
    static func passed(on day: String, today: String, now: Date, calendar: Calendar = .current) -> Set<DayPart> {
        if day != today { return day < today ? Set(DayPart.allCases) : [] }
        if NudgeDay.isPastMidnight(now, calendar: calendar) { return [.morning, .afternoon] }
        switch calendar.component(.hour, from: now) {
        case ..<12: return []
        case ..<17: return [.morning]
        default: return [.morning, .afternoon]
        }
    }

    /// The line under the question, for a promise on `day`, from its pings still to come, soonest first: "Reminds you at
    /// 5 PM", "Reminds you tomorrow at 9 AM", "Reminds you Wed, Dec 30 at 9 AM, and at 5 PM on the day"; "No reminder"
    /// with none. A ping on the promise's own weekday in another week always has its date, so "Tue" is never misread.
    static func reminds(_ toCome: [ReminderItem.Ping], day: String, today: String) -> String {
        guard !toCome.isEmpty else { return "No reminder" }
        let words = { (pings: [ReminderItem.Ping]) in
            pings.map { ping in
                if let dated = ReminderWords.onSameWeekday(ping, as: day, today: today) { return dated }
                // "Today · 9 AM", "Wed, Dec 30 · 9 AM"
                return ReminderWords.ping(ping, today: today).replacingOccurrences(of: " · ", with: " at ")
                    .replacingOccurrences(of: "To", with: "to")
            }
        }
        var when = words(toCome.filter { $0.day < day })
        let onTheDay = toCome.filter { $0.day == day }.map { PromiseItem.clock($0.time) }
        if !onTheDay.isEmpty {
            when.append("at \(list(onTheDay, last: " and "))" + (when.isEmpty ? "" : " on the day"))
        }
        // One after midnight is on the next date.
        when += words(toCome.filter { $0.day > day })
        return "Reminds you " + list(when, last: ", and ")
    }

    /// The default ping of a promise up to a week ahead: an hour before its time, its part's own time, or 9 AM with
    /// neither.
    static func usual(_ fields: PromiseCalls.Fields) -> [ReminderItem.Ping] {
        RepeatItem.usual(time: fields.time, part: fields.partOfDay, promise: true).map { rule in
            // Before 3 AM is the next date by the clock.
            let night = rule.time < "03:00" ? 1 : 0
            return .init(day: LocalDay.adding(night - rule.daysBefore, to: fields.day), time: rule.time)
        }
    }

    /// The ping once its own time has gone by: an hour from now. A part's only while it lasts, and never after the
    /// promise's day.
    static func late(_ fields: PromiseCalls.Fields, now: Date, calendar: Calendar = .current) -> [ReminderItem.Ping] {
        let at = Date(
            timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + 3600) / 60).rounded(.up) * 60)
        // The server's calendar, whichever the phone is set to.
        var dates = Calendar(identifier: .gregorian)
        dates.timeZone = calendar.timeZone
        let parts = dates.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        let ping = ReminderItem.Ping(
            day: String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0),
            time: String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0))
        guard let part = fields.partOfDay else { return [ping] }
        let over = passed(on: fields.day, today: NudgeDay.of(now), now: now, calendar: calendar).contains(part)
        return !over && NudgeDay.of(ping: ping) == fields.day ? [ping] : []
    }

    /// The default pings as the server makes them (rules/reminders.ts, `defaultPromisePings`), so the line says the new
    /// time at the tap; its own answer follows. More than a week ahead there is one 7 days before too.
    static func expected(_ fields: PromiseCalls.Fields, today: String, now: Date) -> [ReminderItem.Ping] {
        let onTheDay = usual(fields)
        if fields.day > LocalDay.adding(7, to: today) {
            let morning = ReminderItem.Ping(day: fields.day, time: "09:00")
            let early = onTheDay.filter { fields.partOfDay != nil || ($0.day, $0.time) < (morning.day, morning.time) }
            return [.init(day: LocalDay.adding(-7, to: fields.day), time: "09:00")]
                + (early.isEmpty ? [morning] : early)
        }
        let left = onTheDay.filter { isAfter($0, now) }
        guard left.isEmpty else { return left }
        guard let time = fields.time else { return late(fields, now: now) }
        return [start(fields.day, time)].filter { isAfter($0, now) }
    }

    /// The moment of a promise on `day` at `time`: before 3 AM is the next date by the clock.
    private static func start(_ day: String, _ time: String) -> ReminderItem.Ping {
        .init(day: LocalDay.adding(time < "03:00" ? 1 : 0, to: day), time: time)
    }

    /// A made promise's reminder as it'll be once what its card shows is saved. A new day or exact time says so once
    /// it's saved.
    static func expected(
        _ reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields, now: Date
    ) -> ReminderItem {
        alike(before, after) ? reminder : moved(reminder, through: [before, after], now: now)
    }

    /// A promise's reminder once its day and time of day go through `fields`, one save each: off when nothing is to come
    /// after the last. What the server says you changed yourself is about the promise as saved, so only the first of them
    /// goes by it.
    static func moved(_ reminder: ReminderItem, through fields: [PromiseCalls.Fields], now: Date) -> ReminderItem {
        var (next, moves) = (reminder, false)
        for (before, after) in zip(fields, fields.dropFirst()) where !same(before, after) {
            if let saved = moved(next, from: before, to: after, now: now) { (next, moves) = (saved, true) }
            next.byHand = nil
        }
        if moves { next.on = next.on && next.pings.contains { !$0.sent } }
        return next
    }

    /// One of those saves, as the server moves the reminder (`movePromiseReminder`), nil when it leaves it: a new time of
    /// day brings its default pings, and so does a new day with a part; one you picked stays as it is, and else goes
    /// with the day and the minutes.
    private static func moved(
        _ reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields, now: Date
    ) -> ReminderItem? {
        let alike = alike(before, after)
        let toCome = PromiseRemindMe.toCome(reminder)
        // A date not made yet is made within the week, so it gets no ping 7 days before.
        let today = reminder.isNotMade ? after.day : NudgeDay.of(now)
        let hasPart = before.partOfDay != nil || after.partOfDay != nil
        guard hasPart || !toCome.isEmpty else { return nil }
        let was =
            usual(before) + expected(before, today: today, now: now)
            + (before.time.map { [start(before.day, $0)] } ?? [])
        // With none left to come, the ones sent say whether you picked them.
        let isDefault =
            reminder.byHand.map { !$0.times }
            ?? (toCome.isEmpty ? reminder.pings : toCome).allSatisfy { has(was, $0) }
        var next = reminder
        next.pings.removeAll { !$0.sent }
        if alike, !(hasPart && isDefault) {
            guard !toCome.isEmpty else { return nil }
            next.pings += RemindChange.moved(toCome, from: .init(before), to: .init(after))
        } else if isDefault {
            next.pings += expected(after, today: today, now: now)
            // Unless you switched it. Without the server's word, off with no ping to come may be that or its time gone by, so
            // it stays off: no reminder is said that may not come.
            if !(reminder.byHand?.switched ?? (reminder.on != before.remindsByDefault)) {
                next.on = after.remindsByDefault
            }
        } else {
            return nil
        }
        next.pings.removeAll { !$0.sent && !isAfter($0, now) }
        return next
    }

    /// The same day and time of day: a save that changes neither.
    private static func same(_ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) -> Bool {
        alike(before, after) && before.day == after.day && before.time == after.time
    }

    /// Both at a time, both for the same part of the day, or neither.
    private static func alike(_ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) -> Bool {
        (before.time == nil) == (after.time == nil) && before.partOfDay == after.partOfDay
    }

    /// Whether `pings` has one at the same moment, sent or not.
    static func has(_ pings: [ReminderItem.Ping], _ ping: ReminderItem.Ping) -> Bool {
        pings.contains { $0.day == ping.day && $0.time == ping.time }
    }

    static func isAfter(_ ping: ReminderItem.Ping, _ now: Date) -> Bool {
        ReminderWords.moment(ping).map { $0 > now } ?? false
    }

    private static func list(_ words: [String], last: String) -> String {
        guard let end = words.last, words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + last + end
    }
}

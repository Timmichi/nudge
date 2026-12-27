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
        let night = time < "03:00" ? 1 : 0
        return [.init(day: LocalDay.adding(night, to: fields.day), time: time)].filter { isAfter($0, now) }
    }

    /// A made promise's reminder as it'll be once what its card shows is saved: a new time of day brings its default
    /// ping, unless you picked the pings or turned it off yourself. A new day or exact time says so once it's saved.
    static func expected(
        _ reminder: ReminderItem, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields, today: String,
        now: Date
    ) -> ReminderItem {
        let toCome = PromiseRemindMe.toCome(reminder)
        let was = usual(before) + expected(before, today: today, now: now)
        guard before.partOfDay != after.partOfDay || (before.time == nil) != (after.time == nil),
            (toCome.isEmpty ? reminder.pings : toCome).allSatisfy({ ping in
                was.contains { $0.day == ping.day && $0.time == ping.time }
            })
        else { return reminder }
        var next = reminder
        next.pings = reminder.pings.filter(\.sent) + expected(after, today: today, now: now)
        if reminder.on == before.remindsByDefault {
            next.on = after.remindsByDefault && next.pings.contains { !$0.sent }
        }
        return next
    }

    private static func isAfter(_ ping: ReminderItem.Ping, _ now: Date) -> Bool {
        ReminderWords.moment(ping).map { $0 > now } ?? false
    }

    private static func list(_ words: [String], last: String) -> String {
        guard let end = words.last, words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + last + end
    }
}

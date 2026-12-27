import Foundation
import NudgeUI

/// The reminder card's pings, counted from its day (spec 012, "The day and its pings"; design A, Tim 2026-12-22): how
/// each reads, how early it is, a new one, and the pings moving with the day.
enum ReminderCardPings {
    /// How many days `ping` comes before `day`: 0 that day, 1 the day before; negative after it (one made before the
    /// card had its own day).
    static func daysBefore(_ ping: ReminderItem.Ping, day: String) -> Int {
        LocalDay.days(from: ping.day, to: day)
    }

    /// A ping on the card: "Pings you that day at 9 AM" ("today" when the day is today), or "Pings you the day before"
    /// with "Sat, Mar 27 at 6 PM" under it; "2 days before", "a week before", "5 days before".
    static func line(_ ping: ReminderItem.Ping, day: String, today: String) -> ReminderPingLine {
        let early = daysBefore(ping, day: day)
        let clock = PromiseItem.clock(ping.time)
        if early == 0 {
            return ReminderPingLine(sentence: "Pings you \(day == today ? "today" : "that day") at \(clock)")
        }
        let words: String =
            switch early {
            case 1: "the day before"
            case 7: "a week before"
            case -1: "the day after"
            case ..<0: "\(-early) days after"
            default: "\(early) days before"
            }
        return ReminderPingLine(sentence: "Pings you \(words)", when: "\(dayWords(ping, today: today)) at \(clock)")
    }

    /// The card's day row: "Due today, Tue Dec 22", "Due tomorrow, Wed Dec 23", or "Due Thu, Dec 24"; "Was
    /// due Sat, Dec 19" for one not ticked whose day has gone by, as its row in the tray says.
    static func dayRow(_ day: String, today: String, done: Bool) -> String {
        let date = ReminderWords.happens(day)
        let plain = date.replacingOccurrences(of: ",", with: "")
        if day == today { return "Due today, \(plain)" }
        if day == LocalDay.adding(1, to: today) { return "Due tomorrow, \(plain)" }
        return "\(ReminderWords.dueWord(day, today: today, done: done)) \(date)"
    }

    /// How early a ping is, as the tray's choices say it; any other gap is Pick a day.
    static func howEarly(_ ping: ReminderItem.Ping, day: String) -> ReminderPingChoices.HowEarly {
        switch daysBefore(ping, day: day) {
        case 0: .thatDay
        case 1: .dayBefore
        case 2: .twoDaysBefore
        case 7: .weekBefore
        default: .pickADay
        }
    }

    /// The day a choice gives, counted back from `day`; Pick a day keeps `picked`.
    static func pingDay(_ choice: ReminderPingChoices.HowEarly, day: String, picked: String) -> String {
        switch choice {
        case .thatDay: day
        case .dayBefore: LocalDay.adding(-1, to: day)
        case .twoDaysBefore: LocalDay.adding(-2, to: day)
        case .weekBefore: LocalDay.adding(-7, to: day)
        case .pickADay: picked
        }
    }

    /// Pick a day's days: the 7 up to the reminder's day, never before today (today alone for a day gone by), and the
    /// ping's own day if it's further back. A row of tiles, so the tray stays short enough for its × and ✓ to show.
    static func pickable(day: String, today: String, picked: String) -> [String] {
        let last = max(day, today)
        let days = (0..<7).map { LocalDay.adding(-$0, to: last) }.filter { $0 >= today }.reversed()
        return Array(Set(days + (picked >= today ? [picked] : []))).sorted()
    }

    /// The choices whose day has gone by.
    static func gone(day: String, today: String) -> Set<ReminderPingChoices.HowEarly> {
        Set(
            ReminderPingChoices.HowEarly.allCases.filter {
                $0 != .pickADay && pingDay($0, day: day, picked: day) < today
            })
    }

    /// A new ping: that day at 9 AM, or an hour from now (to the minute) once that has passed (spec, "The day and its
    /// pings"), but never past the reminder's own day while it lasts: 11:59 PM that day late at night (from
    /// /code-review). A day gone by gets the hour from now, today.
    static func new(day: String, now: Date = .now) -> ReminderItem.Ping {
        let nine = ReminderItem.Ping(day: day, time: "09:00")
        guard let moment = ReminderWords.moment(nine), moment <= now else { return nine }
        let later = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60 + 60).rounded(.up) * 60)
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: later)
        let laterDay = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let lastMinute = ReminderItem.Ping(day: day, time: "23:59")
        if laterDay > day, let end = ReminderWords.moment(lastMinute), end > now { return lastMinute }
        return ReminderItem.Ping(day: laterDay, time: String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0))
    }

    /// The day changed from `from` to `to`: every ping moves as many days, at the same time, each as early as before
    /// (Noah's Mar 28 to Apr 3 moves "a week before" from Mar 21 to Mar 27); one that would be in the past is left off.
    /// Sent ones move too, as new pings, as the server's New day does.
    static func moved(_ pings: [ReminderItem.Ping], from: String, to: String, now: Date = .now) -> [ReminderItem.Ping] {
        guard let a = LocalDay.utcDate(from), let b = LocalDay.utcDate(to) else { return [] }
        let shift = Int((b.timeIntervalSince(a) / 86_400).rounded())
        let moved = pings.map { ReminderItem.Ping(day: LocalDay.adding(shift, to: $0.day), time: $0.time) }
            .filter { ReminderWords.moment($0).map { $0 > now } ?? false }
        return sorted(Array(Set(moved)))
    }

    static func sorted(_ pings: [ReminderItem.Ping]) -> [ReminderItem.Ping] {
        pings.sorted { ($0.day, $0.time) < ($1.day, $1.time) }
    }

    /// "Today", "Tomorrow", or "Sat, Mar 27".
    private static func dayWords(_ ping: ReminderItem.Ping, today: String) -> String {
        if ping.day == today { return "Today" }
        if ReminderWords.isTomorrow(ping, today: today) { return "Tomorrow" }
        return ReminderWords.happens(ping.day)
    }
}

/// The reminder card's day and pings while it's open. Each day picked is counted from the pings you last had by hand (as
/// the card opened, or since you changed one), never from the day before it: a ping whose time has passed on one day you
/// try is back on the next, and trying two days never makes two of it.
struct ReminderCardPlan {
    /// nil for No day yet.
    private(set) var day: String?
    /// Soonest first.
    private(set) var toCome: [ReminderItem.Ping]
    /// Kept as they rang.
    let sent: [ReminderItem.Ping]
    private let openedOn: String?
    /// One that repeats: its pings are every date's, so one whose time has passed today still counts.
    private(set) var repeats: Bool
    /// Changed by hand on another day, where the sent pings showed as new ones: what's left there is what you kept.
    private var sentTakenOver = false
    private var countedFrom: (day: String?, pings: [ReminderItem.Ping])
    private var pickedAt = Date.distantPast

    init(day: String?, pings: [ReminderItem.Ping], repeats: Bool = false) {
        self.day = day
        self.repeats = repeats
        toCome = pings.filter { !$0.sent }
        sent = pings.filter(\.sent)
        openedOn = day
        countedFrom = (day, pings)
    }

    /// Another day: the pings move with it, each as early as before, the sent ones as new pings; No day yet has none.
    mutating func move(to picked: String?, now: Date = .now) {
        day = picked
        pickedAt = now
        toCome = []
        guard let picked, let from = countedFrom.day else { return }
        toCome = ReminderCardPings.moved(countedFrom.pings, from: from, to: picked, now: passed(now))
    }

    /// Repeats set on the card, or taken off again. The sent ones are then every date's too, and one whose day has gone
    /// by, or with none, starts today.
    mutating func setRepeats(_ on: Bool, today: String, now: Date = .now) {
        guard on != repeats else { return }
        repeats = on
        move(to: on ? max(day ?? today, today) : day, now: now)
    }

    /// A ping added, changed or removed on the card.
    mutating func set(_ pings: [ReminderItem.Ping]) {
        toCome = ReminderCardPings.sorted(Array(Set(pings)))
        if repeats || day != openedOn { sentTakenOver = true }
        countedFrom = (day, toCome + (sentTakenOver ? [] : sent))
    }

    /// What's sent when it's saved: the sent ones stay as they rang. With No day yet, none at all: sent as they were,
    /// the server would give the reminder the day of its last one.
    var saved: [ReminderItem.Ping] { day == nil ? [] : (repeats ? [] : sent) + toCome }

    /// The ping at `index` opened to be changed, or with nil a new one; nil with No day yet.
    func edit(_ index: Int?, now: Date = .now) -> PingEdit? {
        guard let day, index.map(toCome.indices.contains) ?? true else { return nil }
        let was = index.map { toCome[$0] }
        let ping = was ?? ReminderCardPings.new(day: day, now: passed(now))
        return PingEdit(
            index: index ?? toCome.count, was: was, howEarly: ReminderCardPings.howEarly(ping, day: day),
            picked: ping.day, time: ping.time)
    }

    /// The first one that rings on the day picked: on a repeat, one kept for its other dates can have passed.
    var next: ReminderItem.Ping? { toCome.first { ReminderWords.moment($0).map { $0 > pickedAt } ?? false } }

    /// The pings to come, with the one being changed as it stands.
    func toCome(with edit: PingEdit?) -> [ReminderItem.Ping] {
        guard let edit, let day else { return toCome }
        var pings = toCome
        let ping = edit.ping(day: day)
        if edit.index < pings.count { pings[edit.index] = ping } else { pings.append(ping) }
        return pings
    }

    /// ✓ on a ping: kept as picked. False when its time has passed, and then nothing changes.
    mutating func keep(_ edit: PingEdit, now: Date = .now) -> Bool {
        guard let day, let moment = ReminderWords.moment(edit.ping(day: day)), moment > passed(now) else {
            return false
        }
        set(toCome(with: edit))
        return true
    }

    /// A ping up to here has passed for good.
    private func passed(_ now: Date) -> Date { repeats ? .distantPast : now }

    /// Remove this ping.
    mutating func remove(_ edit: PingEdit) {
        var pings = toCome
        if edit.index < pings.count { pings.remove(at: edit.index) }
        set(pings)
    }
}

extension LocalDay {
    /// How many days `to` comes after `from`; negative before it.
    static func days(from: String, to: String) -> Int {
        guard let from = utcDate(from), let to = utcDate(to) else { return 0 }
        return Int((to.timeIntervalSince(from) / 86_400).rounded())
    }

    /// A "YYYY-MM-DD" as midnight UTC, for counting whole days between two.
    static func utcDate(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

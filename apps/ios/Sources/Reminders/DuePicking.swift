import Foundation
import NudgeUI

/// A tray row's day and pings while "Due day and pings" is open on it (spec 012, "The due day tray"): what's picked so
/// far, and the words for it. Nothing is sent until ✓.
struct DuePicking {
    /// What it's compared with, to say and send what changed.
    var reminder: ReminderItem
    let today: String
    private(set) var plan: ReminderCardPlan
    /// The ping open on its own page, as picked so far; nil on the due day's.
    var ping: PingEdit? { didSet { refused = false } }
    /// ✓ on a ping whose time has passed: its page stays and says so.
    private(set) var refused = false
    /// More… was tapped: the month shows.
    var month = false
    /// The day last picked past the tiles.
    private var later: String?

    /// One whose day has gone by opens on today, so ✓ does what the tray shows.
    init(_ reminder: ReminderItem, today: String, now: Date = .now) {
        let reminder = reminder.forEditing
        self.reminder = reminder
        self.today = today
        plan = ReminderCardPlan(day: reminder.day, pings: reminder.pings, repeats: reminder.regularId != nil)
        guard let day = reminder.day else { return }
        if day < today { pick(today, now: now) } else { keepTile(day) }
    }

    /// Today and the next 4 days; a later day takes the last one's place, so there are always 5.
    var tiles: [String] {
        let days = (0..<5).map { LocalDay.adding($0, to: today) }
        return later.map { days.dropLast() + [$0] } ?? days
    }

    private mutating func keepTile(_ day: String) {
        if day > LocalDay.adding(4, to: today) { later = day }
    }

    /// A day tapped, or No day yet with nil: the pings move with it.
    mutating func pick(_ day: String?, now: Date = .now) {
        month = false
        if let day { keepTile(day) }
        if day != plan.day { plan.move(to: day, now: now) }
    }

    /// ✓ on a ping: back to the due day with it kept, unless its time has passed.
    mutating func keepPing(now: Date = .now) {
        guard let ping else { return }
        if plan.keep(ping, now: now) { self.ping = nil } else { refused = true }
    }

    /// A ping opened to be changed, or with nil a new one.
    mutating func open(_ index: Int?, now: Date = .now) { ping = plan.edit(index, now: now) }

    /// ✓ on the due day: a ping picked here whose time has gone by since opens again and says so. Whether one did.
    /// Not on one that repeats, whose next date still has it.
    mutating func reopensPassed(now: Date = .now) -> Bool {
        guard reminder.regularId == nil else { return false }
        let index = plan.toCome.firstIndex { ping in
            !before.contains(ping) && ReminderWords.moment(ping).map { $0 <= now } ?? false
        }
        guard let index else { return false }
        open(index, now: now)
        refused = true
        return true
    }

    mutating func removePing() {
        if let ping { plan.remove(ping) }
        ping = nil
    }

    /// The reminder as picked so far, for its row over the tray.
    var shown: ReminderItem {
        var shown = reminder
        shown.happensOn = plan.day
        shown.day = plan.day
        shown.pings = plan.sent + ReminderCardPings.sorted(plan.toCome(with: ping))
        return shown
    }

    private var moved: Bool { plan.day != reminder.day }
    private var before: [ReminderItem.Ping] { reminder.pings.filter { !$0.sent } }
    var changed: Bool { moved || Set(plan.toCome) != Set(before) }

    /// What ✓ sends. The day goes too when only a ping changed: with none of its own, it would follow the last ping.
    func save(to fields: inout ReminderDraft) {
        guard changed else { return }
        fields.happensOn = plan.day
        fields.pings = plan.saved
    }

    /// Under the title, what changed and what it was: "Thu, Nov 26 · was today", or with the same day "Pings 9 PM · was
    /// 6 PM"; nil while nothing has.
    var detail: String? {
        guard changed else { return nil }
        if moved {
            let was = reminder.day.map { ReminderWords.dayWord($0, today: today) } ?? "no day yet"
            return "\(plan.day.map(ReminderWords.happens) ?? "No day yet") · was \(was)"
        }
        let now = plan.toCome
        let was = before.first { !now.contains($0) }.map { "was \(ReminderWords.time($0, today: today))" }
        if now.isEmpty { return ["No ping", was].compactMap(\.self).joined(separator: " · ") }
        if !before.isEmpty, now.count != before.count {
            return "\(now.count) \(now.count == 1 ? "ping" : "pings") · was \(before.count)"
        }
        let new = now.first { !before.contains($0) }.map { "Pings \(ReminderWords.time($0, today: today))" }
        return [new, was].compactMap(\.self).joined(separator: " · ")
    }

    /// The pill once it's saved: "Moved to Thu, Nov 26" over its next ping, or with the same day "Pings you today at 9
    /// PM". `detail`: nil for the reminder's words. nil when nothing changed.
    var pill: (title: String, detail: String?)? {
        guard changed else { return nil }
        guard moved else { return (plan.toCome.first { !before.contains($0) }.map(pingsYou) ?? "Ping removed", nil) }
        let day = plan.day.map { $0 == today ? "today" : ReminderWords.happens($0) } ?? "No day yet"
        return ("Moved to \(day)", plan.toCome.first.map(pingsYou))
    }

    /// "Pings you Wed at 6 PM".
    private func pingsYou(_ ping: ReminderItem.Ping) -> String {
        "Pings you \(ReminderWords.dayWord(ping.day, today: today)) at \(PromiseItem.clock(ping.time))"
    }
}

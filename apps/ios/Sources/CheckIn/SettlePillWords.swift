import Foundation
import NudgeUI

/// The "to settle" pill's words, under the strip while anything waits.
extension CheckInStore {
    /// The pill under the strip while anything waits, about the soonest-closing day that can be missed (main spec F7,
    /// wording 2026-12-15): "3 to settle · Monday counts as missed at 8:40 PM", or "Settle by 8:40 PM to keep your
    /// 12-day streak" when that day would end it. A day whose rows can all be left (nudges made after it began) can't
    /// be missed, so with only those waiting it says "1 to settle · closes at 8:40 PM". A closing time after today says
    /// its day ("tomorrow at 3:05 AM", "Settle by tomorrow 3:05 AM"; further out, the weekday). In the last hour the
    /// time counts down ("… in 42 min"), and once it's past it says "now". It counts only rows still unanswered ("1 to
    /// settle"): nil once every row is answered, or with nothing waiting.
    func pillWords(now: Date) -> String? {
        let canBeMissed = soonestMissable
        let open = days.filter { day in day.rows.contains { unanswered($0) } }
        guard let soonest = canBeMissed ?? open.min(by: { $0.closesAt < $1.closesAt }) else { return nil }
        let count = rows.filter(unanswered).count
        let left = soonest.closesAt.timeIntervalSince(now)
        // The pill wraps to two lines; no-break spaces and hyphen keep "at 8:40 PM", "in 42 min" and "12-day" whole.
        let time = Self.time(soonest.closesAt)
        let day = Self.dayWord(soonest.closesAt, now: now)
        // Past its closing time the server settles it on its next run, and the next read takes it away. Under a
        // minute left still counts as "in 1 min".
        let minutes = max(1, Int(left / 60))
        let soon = left <= 0 ? "now" : left < 3600 ? "in\u{A0}\(minutes)\u{A0}min" : nil
        if soonest.streakAtRisk {
            let by = "by\u{A0}" + [day, time].compactMap { $0 }.joined(separator: " ")
            return "Settle \(soon ?? by) to keep your \(soonest.streak)\u{2011}day streak"
        }
        let at = [day, "at\u{A0}\(time)"].compactMap { $0 }.joined(separator: " ")
        guard canBeMissed != nil else { return "\(count) to settle · closes \(soon ?? at)" }
        let weekday = LocalDay.words(soonest.day, .dateTime.weekday(.wide))
        return "\(count) to settle · \(weekday) counts as missed \(soon ?? at)"
    }

    /// The soonest-closing day with a row that still needs an answer: the one that counts as missed if left. nil when
    /// only rows you can leave (nudges made after the day began) wait.
    var soonestMissable: CheckInDay? {
        days.filter { $0.rows.contains { $0.needsAnswer && unanswered($0) } }.min { $0.closesAt < $1.closesAt }
    }

    /// A row with no saved answer, on a day still open.
    func unanswered(_ row: CheckInRow) -> Bool { given[row.id] == nil && !closedDays.contains(row.day) }

    /// nil when `date` is today, "tomorrow", or its weekday ("Thursday") further out.
    static func dayWord(_ date: Date, now: Date) -> String? {
        let calendar = Calendar.current
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        if days <= 0 { return nil }
        if days == 1 { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }
}

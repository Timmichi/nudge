import Foundation
import NudgeUI

/// The "to settle" pill's words, under the strip while anything waits.
extension CheckInStore {
    /// The pill under the strip while anything waits, about the day that closes soonest (main spec F7, wording
    /// 2026-12-15): "3 to settle · Monday counts as missed at 8:40 PM", or "Settle by 8:40 PM to keep your 12-day
    /// streak" when that day would end it. A closing time after today says its day ("tomorrow at 3:05 AM", "Settle by
    /// tomorrow 3:05 AM"; further out, the weekday). In the last hour the time counts down ("… in 42 min"), and once
    /// it's past it says "now". nil with nothing waiting.
    func pillWords(now: Date) -> String? {
        guard let soonest = days.min(by: { $0.closesAt < $1.closesAt }) else { return nil }
        let minutes = Int(soonest.closesAt.timeIntervalSince(now) / 60)
        // The pill wraps to two lines; no-break spaces and hyphen keep "at 8:40 PM", "in 42 min" and "12-day" whole.
        let time = Self.time(soonest.closesAt)
        let day = Self.dayWord(soonest.closesAt, now: now)
        // Past its closing time the server settles it on its next run, and the next read takes it away.
        let soon = minutes <= 0 ? "now" : minutes < 60 ? "in\u{A0}\(minutes)\u{A0}min" : nil
        if soonest.streakAtRisk {
            let by = "by\u{A0}" + [day, time].compactMap { $0 }.joined(separator: " ")
            return "Settle \(soon ?? by) to keep your \(soonest.streak)\u{2011}day streak"
        }
        let at = [day, "at\u{A0}\(time)"].compactMap { $0 }.joined(separator: " ")
        let weekday = LocalDay.words(soonest.day, .dateTime.weekday(.wide))
        return "\(rows.count) to settle · \(weekday) counts as missed \(soon ?? at)"
    }

    /// nil when `date` is today, "tomorrow", or its weekday ("Thursday") further out.
    private static func dayWord(_ date: Date, now: Date) -> String? {
        let calendar = Calendar.current
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        if days <= 0 { return nil }
        if days == 1 { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }
}

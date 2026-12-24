import Foundation

/// A calendar day counted in days, so adding and comparing need no time zone.
struct CalendarDay: Comparable {
    let number: Int
    let year: Int
    let month: Int
    let date: Int

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    init(number: Int) {
        self.number = number
        let parts = Self.calendar.dateComponents(
            [.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86_400))
        (year, month, date) = (parts.year ?? 0, parts.month ?? 1, parts.day ?? 1)
    }

    /// Nil when there's no such day (Feb 30).
    init?(_ year: Int, _ month: Int, _ date: Int) {
        guard (1...12).contains(month), (1...31).contains(date),
            let made = Self.calendar.date(from: DateComponents(year: year, month: month, day: date))
        else { return nil }
        self.init(number: Int((made.timeIntervalSince1970 / 86_400).rounded()))
        guard self.month == month, self.date == date else { return nil }
    }

    /// From "2026-12-22".
    init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
    }

    var text: String { String(format: "%04d-%02d-%02d", year, month, date) }
    /// Sunday 0; day 0 was a Thursday.
    var weekday: Int { ((number + 4) % 7 + 7) % 7 }
    var monday: CalendarDay { self + -((weekday + 6) % 7) }
    var first: CalendarDay { self + (1 - date) }

    /// The same day `months` later, or that month's last day.
    func adding(months: Int) -> CalendarDay {
        let count = year * 12 + month - 1 + months
        let start = CalendarDay(count / 12, count % 12 + 1, 1) ?? self
        let next = CalendarDay((count + 1) / 12, (count + 1) % 12 + 1, 1) ?? self
        return start + (min(date, next.number - start.number) - 1)
    }

    static func + (day: CalendarDay, days: Int) -> CalendarDay { CalendarDay(number: day.number + days) }
    static func < (one: CalendarDay, other: CalendarDay) -> Bool { one.number < other.number }
}

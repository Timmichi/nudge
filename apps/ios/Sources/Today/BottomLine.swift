import Foundation

/// The one line under Today's bubbles, centred above the reminders tray (spec F3, Tim 2026-12-13). Only one thing is
/// ever on it.
enum BottomLine: Equatable {
    /// The one-time hint: "Hold a bubble, then drag it to an action", later "Swipe sideways to see other days".
    case hint
    /// More bubbles than fit: "N more ›" at the start, "↺ Back to start" while scrolled.
    case more
    case backToStart
    case nothing

    /// Holding a bubble hides the line. A hint that's showing comes first, even with the strip left scrolled (a swipe
    /// ends it, so it's never spent unseen); then the strip's pill, when there are more bubbles than fit.
    static func showing(hintDue: Bool, more: Bool, scrolled: Bool, held: Bool) -> BottomLine {
        if held { return .nothing }
        if hintDue { return .hint }
        guard more else { return .nothing }
        return scrolled ? .backToStart : .more
    }

    /// Which one-time hint is left to show: until the first hold-and-drop, the hold hint while there's a bubble to
    /// hold; then, until the first change of day, the days hint while there are other days; after that, none ever.
    enum Hint: Equatable {
        case hold, days

        var words: (systemImage: String, text: String) {
            switch self {
            case .hold: ("hand.tap", "Hold a bubble, then drag it to an action")
            case .days: ("hand.draw", "Swipe sideways to see other days")
            }
        }
    }

    static func hint(heldOnce: Bool, pagedOnce: Bool, bubbles: Bool, otherDays: Bool) -> Hint? {
        if pagedOnce { return nil }
        if !heldOnce { return bubbles ? .hold : nil }
        return otherDays ? .days : nil
    }

    /// Nudge's day starts at 3 AM, not midnight, for every feature (spec).
    static let dayStartsAtHour = 3

    /// A hint shows at most once a day: it's due again once the Nudge day it last showed in is over (at 3 AM).
    static func hintDue(lastShown: Date, now: Date, calendar: Calendar = .current) -> Bool {
        // Today's 3 AM by the calendar, or the day before's while it's not 3 AM yet: right on daylight-saving days too.
        let today =
            calendar.date(bySettingHour: dayStartsAtHour, minute: 0, second: 0, of: now)
            ?? calendar.startOfDay(for: now)
        let start = now >= today ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return lastShown < start
    }
}

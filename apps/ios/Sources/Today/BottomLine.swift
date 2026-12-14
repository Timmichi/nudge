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

    /// Nudge's day starts at 3 AM, not midnight, for every feature (spec).
    static let dayStartsAtHour = 3

    /// A hint shows at most once a day: it's due again once the Nudge day it last showed in is over (at 3 AM).
    static func hintDue(lastShown: Date, now: Date, calendar: Calendar = .current) -> Bool {
        let inNudgeDay = calendar.date(byAdding: .hour, value: -dayStartsAtHour, to: now) ?? now
        let start =
            calendar.date(bySettingHour: dayStartsAtHour, minute: 0, second: 0, of: inNudgeDay)
            ?? calendar.startOfDay(for: now)
        return lastShown < start
    }
}

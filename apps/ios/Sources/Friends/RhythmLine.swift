import Foundation
import NudgeUI

/// What Save on the rhythm sheet would do with one choice, as the server worked it out (GET
/// /v1/friends/:id/rhythm-choices, specs/006-nudges 5a and 7c): the phone never computes a due day.
struct RhythmChoice: Equatable {
    /// Days, or nil for No rhythm.
    let rhythm: Int?
    /// The due day after Save ("YYYY-MM-DD"), or nil with No rhythm.
    let dueOn: String?
    /// A less often rhythm, which starts at the next catch-up.
    let waitsForCatchUp: Bool
}

/// The line above Save on the rhythm sheet (spec "Screens" 5, board "Exploring · F5 rhythm picker live line").
enum RhythmLine {
    struct Words: Equatable {
        let title: String
        var detail: String?
        var systemImage = "calendar.badge.clock"
        /// Save would change nothing, so it's dimmed.
        var noChange = false
    }

    /// `rhythm` and `nextRhythm` are the friend's now: the rhythm running and one waiting for the next catch-up. On a
    /// break nothing is due, so the server sends no due day for any choice.
    static func words(for choice: RhythmChoice, rhythm: Int?, nextRhythm: Int?, name: String) -> Words {
        guard let days = choice.rhythm else {
            return Words(
                title: "No rhythm nudges for \(name)", systemImage: "calendar.badge.minus",
                noChange: (nextRhythm ?? rhythm) == nil)
        }
        if days == (nextRhythm ?? rhythm) {
            return Words(title: "\(choice.dueOn.map { "Due \(day($0))" } ?? often(days)) · no change", noChange: true)
        }
        if choice.waitsForCatchUp {
            return Words(
                title: "\(often(days)) after your next catch-up", detail: choice.dueOn.map { "Still due \(day($0))" })
        }
        guard let due = choice.dueOn else { return Words(title: "\(often(days)) after your break") }
        return Words(title: "Next due \(day(due))")
    }

    /// "Monthly", "Weekly", or the picker's own words ("Every 3 months", "Every 10 days").
    static func often(_ days: Int) -> String {
        switch days {
        case 1: "Daily"
        case 7: "Weekly"
        case 30: "Monthly"
        case 365: "Yearly"
        default: Rhythm.words(days)
        }
    }

    /// "Sat Dec 19".
    private static func day(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            .replacingOccurrences(of: ",", with: "")
    }
}

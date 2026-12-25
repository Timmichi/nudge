import Foundation

/// One day waiting in the check-in (specs/008-stars-streak, "The API": GET /check-in): what was left open on it, when
/// its check-in closes (12 hours from first seen, never past 7 days), and whether missing it would end the streak.
struct CheckInDay: Identifiable, Equatable, Sendable {
    /// "2026-12-14".
    let day: String
    let closesAt: Date
    var rows: [CheckInRow]
    /// Whether this day, missed, would end the streak, and how long that streak is.
    var streakAtRisk = false
    var streak = 0
    /// What it comes to as it stands, the server's word (specs/008-stars-streak, "Finishing the check-in").
    var standing = CheckInStanding.open

    var id: String { day }
}

/// What a waiting day comes to if nothing more is answered, as the server's settling works it out (GET /check-in's
/// `standing`): open while a row that needs an answer waits; else showed up (it clears and the streak goes up), quiet
/// or missed. The server counts what was done or broken on Today that day, which the sheet's rows don't show.
enum CheckInStanding: String, Sendable {
    case showedUp = "showed_up"
    case quiet, missed, open
}

/// One thing left open on a day, for one friend: a promise, a rhythm nudge, a just-in-time nudge or a birthday, with
/// its two answers (main spec F7: a promise Yes or No, a rhythm nudge Yes or Move to today, the others Yes or Skip).
struct CheckInRow: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case promise
        case rhythm
        case justInTime = "just_in_time"
        case birthday
    }

    /// The day it was left open on ("2026-12-14"): the same rhythm nudge can wait on more than one day.
    let day: String
    let bubbleId: String
    let friendId: String?
    let title: String
    let kind: Kind
    let answers: [CheckInAnswer]
    /// False for a row that may be left blank and settle as it stands: a nudge Nudge made
    /// after the day had started.
    let needsAnswer: Bool
    /// Its answer, when one is saved already (a sheet opened again shows it).
    var given: CheckInGiven?
    /// The server's question under a No: "Still want to text Jeun?", "Still want hotpot with Ingrid?" (docs/copy.md,
    /// "Names in sentences").
    var stillWant: String? = nil

    var id: String { Self.id(day: day, bubbleId: bubbleId, friendId: friendId) }

    static func id(day: String, bubbleId: String, friendId: String?) -> String {
        "\(day)/\(bubbleId.lowercased())/\(friendId?.lowercased() ?? "")"
    }
}

/// A row's saved answer (specs/008-stars-streak, "Answers count on Save"): the answer, what was picked under a No (nil
/// for a plain No), and the stars it paid.
struct CheckInGiven: Equatable, Sendable {
    let answer: CheckInAnswer
    let then: StillWant?
    let stars: Int
}

/// One row's answer as picked, then sent by Save: the row, its answer and what was picked under a No (nil for a plain
/// No). A retry sends the same `actionId`, so it counts once.
struct CheckInTap: Equatable, Sendable {
    let actionId: String
    let row: CheckInRow
    let answer: CheckInAnswer
    let then: StillWant?

    /// Waits for a day before it can be saved.
    var needsDay: Bool { then?.needsDay ?? false }
}

/// What a sent answer came to.
enum CheckInTapped: Equatable, Sendable {
    /// Saved: the answer, your stars now (for the stars chip), the other rows it took away (a kept promise floats off
    /// that friend's rhythm nudge), by bubble, friend and day, and what its day comes to now.
    case saved(CheckInGiven, stars: StarsNow, closed: [String], standing: CheckInStanding = .open)
    /// The row doesn't wait any more (its day settled or closed, or it was answered elsewhere), or the server refused
    /// the answer: read the check-in again.
    case notWaiting
    /// It didn't go through: the row says "Couldn't save · Try again".
    case failed
}

/// All your stars and this week's, as the stars chip shows them.
struct StarsNow: Equatable, Sendable {
    let total: Int
    let week: Int
}

/// A row's answer, in the API's words.
enum CheckInAnswer: String, Sendable, CaseIterable {
    case yes
    case no
    case moveToToday = "move_to_today"
    case skip

    var words: String {
        switch self {
        case .yes: "Yes"
        case .no: "No"
        case .moveToToday: "Move to today"
        case .skip: "Skip"
        }
    }
}

/// After a No on a promise, "Still want to call Priya?" (main spec F4, "What happens to the promised thing"). Skip is
/// the plain No. A pick that needs a day can't be saved until one is tapped.
enum StillWant: Equatable, Sendable {
    /// A new promise on one of the next 7 days; nil until a day is picked.
    case pickNewDay(String?)
    /// It happened on another of the last 7 days after all; nil until a day is picked.
    case didItAnotherDay(String?)
    /// A reminder for today at the default time.
    case remindMe
    case skip
    /// "Priya cancelled": takes the No back as not counting.
    case friendCancelled

    /// Waits for a day before it can be saved.
    var needsDay: Bool {
        switch self {
        case .pickNewDay(nil), .didItAnotherDay(nil): true
        default: false
        }
    }
}

/// Where the check-in comes from: the server (`CheckInCalls`), or a stand-in in the tests.
@MainActor protocol CheckInSource {
    /// The waiting days, oldest first, with the rows already answered; nil when the read failed.
    func waiting() async -> [CheckInDay]?
    /// Saves one row's answer.
    func answer(_ tap: CheckInTap) async -> CheckInTapped
}

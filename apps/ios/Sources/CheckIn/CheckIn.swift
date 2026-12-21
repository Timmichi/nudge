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

    var id: String { day }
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
    /// nil on a promise to yourself.
    let friendId: String?
    let title: String
    let kind: Kind
    let answers: [CheckInAnswer]
    /// False for a row that may be left blank and settle as it stands: a promise to yourself, or a nudge Nudge made
    /// after the day had started.
    let needsAnswer: Bool
    /// Its answer, when a tap already saved one (a sheet opened again shows it).
    var given: CheckInGiven?

    var id: String { Self.id(day: day, bubbleId: bubbleId, friendId: friendId) }

    static func id(day: String, bubbleId: String, friendId: String?) -> String {
        "\(day)/\(bubbleId.lowercased())/\(friendId?.lowercased() ?? "")"
    }
}

/// A row's saved answer (specs/008-stars-streak, "Each tap counts"): the answer, what was picked under a No (nil for a
/// plain No), and the stars it paid.
struct CheckInGiven: Equatable, Sendable {
    let answer: CheckInAnswer
    let then: StillWant?
    let stars: Int
}

/// One tap, as sent: the row, its answer and what was picked under a No. A retry sends the same `actionId`, so it
/// counts once.
struct CheckInTap: Equatable, Sendable {
    let actionId: String
    let row: CheckInRow
    let answer: CheckInAnswer
    let then: StillWant?
}

/// What a tap came to.
enum CheckInTapped: Equatable, Sendable {
    /// Saved: the answer, your stars now (for the stars chip), and the other rows it took away (a kept promise
    /// floats off that friend's rhythm nudge), by bubble, friend and day.
    case saved(CheckInGiven, stars: StarsNow, closed: [String])
    /// The row doesn't wait any more: its day settled or closed. Read the check-in again.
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

/// After a No on a promise, "Still want to call Priya?" (main spec F4, "What happens to the promised thing"). Skip
/// unless changed, so Submit stays on and nothing comes back later by surprise.
enum StillWant: Equatable, Sendable {
    /// A new promise on one of the next 7 days; nil until a day is picked.
    case pickNewDay(String?)
    /// It happened on another of the last 7 days after all; nil until a day is picked.
    case didItAnotherDay(String?)
    /// Reminders come with F11: it says so ("Soon") and saves nothing.
    case remindMe
    case skip
    /// "Priya cancelled": takes the No back as not counting.
    case friendCancelled

    /// Waits for a day before Submit can go.
    var needsDay: Bool {
        switch self {
        case .pickNewDay(nil), .didItAnotherDay(nil): true
        default: false
        }
    }
}

/// What Submit came to.
enum CheckInSubmitted: Equatable, Sendable {
    case settled
    /// None of the answers still waited (a resend, or the check-in closed by itself): read it again, nothing failed.
    case reload
    /// It didn't go through: the sheet says so and keeps your answers.
    case failed
}

/// Where the check-in comes from: the server (`CheckInCalls`), or a stand-in in the tests.
@MainActor protocol CheckInSource {
    /// The waiting days, oldest first, with the rows already answered; nil when the read failed.
    func waiting() async -> [CheckInDay]?
    /// Saves one tap.
    func answer(_ tap: CheckInTap) async -> CheckInTapped
    /// Settles the answered days (until the sheet answers each tap).
    func submit(actionId: String, answers: [CheckInStore.Sent]) async -> CheckInSubmitted
}

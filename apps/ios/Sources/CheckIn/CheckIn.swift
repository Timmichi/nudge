import Foundation

/// One day waiting in the check-in (specs/008-stars-streak, "The API": GET /check-in): what was left open on it, and
/// when its check-in closes (12 hours from first seen, never past 7 days).
struct CheckInDay: Identifiable, Equatable, Sendable {
    /// "2026-12-14".
    let day: String
    let closesAt: Date
    let rows: [CheckInRow]
    /// Whether this day, missed, would end the streak, and how long that streak is: the server works both out (F7
    /// server track); until then false and 0.
    var streakAtRisk = false
    var streak = 0

    var id: String { day }
}

/// One thing left open on a day, for one friend: a promise, a rhythm nudge or a just-in-time nudge, with its two
/// answers (main spec F7: a promise Yes or No, a rhythm nudge Yes or Move to today, a just-in-time nudge Yes or Skip).
struct CheckInRow: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case promise
        case rhythm
        case justInTime = "just_in_time"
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

    var id: String { "\(day)/\(bubbleId)/\(friendId ?? "")" }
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

/// Where the check-in comes from. The server's GET and POST /check-in are being built (F7 task 5); until they land the
/// app reads nothing, and the screenshots use `CheckInSamples`.
@MainActor protocol CheckInSource {
    /// The waiting days, oldest first; nil when the read failed.
    func waiting() async -> [CheckInDay]?
    /// Settles the answered days. False when it didn't go through.
    func submit(actionId: String, answers: [CheckInStore.Sent]) async -> Bool
}

/// No check-in to read yet: the server's routes come with F7 task 5.
struct NoCheckInYet: CheckInSource {
    func waiting() async -> [CheckInDay]? { [] }
    func submit(actionId: String, answers: [CheckInStore.Sent]) async -> Bool { false }
}

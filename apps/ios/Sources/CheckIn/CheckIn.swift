import Foundation
import NudgeUI

/// One friend on one missed day that waits for an answer (specs/008-stars-streak, "The morning check-in"): a promise
/// you didn't tick off, or their due day that passed with nothing done.
struct CheckInRow: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case promise
        case dueDay = "due_day"
    }

    /// The day it was for, "2026-12-30".
    let day: String
    let bubbleId: String
    let friendId: String
    /// The friend's name as the rest of the app says it, "Mom".
    let name: String
    var contactId: String? = nil
    let kind: Kind
    /// What you promised, naming them: "Call Mom", "Basketball with Sam".
    let title: String
    /// The repeat it came from: its missed dates are one question.
    var regularId: String? = nil

    var id: String { Self.id(day: day, bubbleId: bubbleId, friendId: friendId) }

    static func id(day: String, bubbleId: String, friendId: String) -> String {
        "\(day)/\(bubbleId.lowercased())/\(friendId.lowercased())"
    }
}

enum CheckInAnswer: String, Codable, Sendable, CaseIterable {
    case yes, cancelled
    /// Didn't: it stays on Today as late.
    case notYet = "not_yet"
    case letGo = "let_go"
}

/// The answer a row gets. `countsAs` goes with a Yes to a due day, `doneOn` with a Yes on another day than the row's.
struct CheckInGiven: Equatable, Codable, Sendable {
    let answer: CheckInAnswer
    var countsAs: String? = nil
    var doneOn: String? = nil
}

/// Rows answered together: one bubble's friends, or a repeating promise's missed dates.
struct CheckInQuestion: Identifiable, Equatable, Sendable {
    let id: String
    var rows: [CheckInRow]

    var kind: CheckInRow.Kind { rows[0].kind }
    /// The first day it was missed.
    var day: String { rows.map(\.day).min() ?? rows[0].day }
    /// A repeating promise's missed dates, when it has more than one.
    var dates: [String] {
        let days = Set(rows.map(\.day)).sorted()
        return kind == .promise && days.count > 1 ? days : []
    }
    /// One row for each friend it's with.
    var friends: [CheckInRow] {
        rows.reduce(into: []) { all, row in
            if !all.contains(where: { $0.friendId == row.friendId }) { all.append(row) }
        }
    }

    /// The days a Did it can have been on, once one from before yesterday asks which: the missed day up to yesterday.
    /// Empty when there's nothing to ask, or its dates are ticked instead.
    func daysToPick(today: String) -> [String] {
        guard dates.isEmpty else { return [] }
        let days = (1...6).reversed().map { LocalDay.adding(-$0, to: today) }.filter { $0 >= day }
        return days.count > 1 ? days : []
    }

    static func of(_ rows: [CheckInRow]) -> [CheckInQuestion] {
        rows.reduce(into: []) { all, row in
            let id = (row.regularId ?? row.bubbleId).lowercased()
            if let i = all.firstIndex(where: { $0.id == id }) {
                all[i].rows.append(row)
            } else {
                all.append(CheckInQuestion(id: id, rows: [row]))
            }
        }
    }
}

/// What's picked for one question. Nothing is sent until Open Today.
struct CheckInPick: Equatable, Sendable {
    var answer: CheckInAnswer
    var countsAs: CountsAs? = nil
    var doneOn: String? = nil
    /// The dates of a repeating promise you did.
    var dates: Set<String> = []

    /// Whether it says all that Open Today sends: a Yes to a due day says what you did, and one from days ago which day.
    func isReady(for question: CheckInQuestion, today: String) -> Bool {
        guard answer == .yes else { return true }
        if question.kind == .dueDay && countsAs == nil { return false }
        if !question.dates.isEmpty { return !dates.isEmpty }
        return question.daysToPick(today: today).isEmpty || doneOn != nil
    }

    /// The answer one row gets: a date you didn't tick stays on Today as late.
    func given(for row: CheckInRow, in question: CheckInQuestion) -> CheckInGiven {
        guard answer == .yes else { return CheckInGiven(answer: answer) }
        if !question.dates.isEmpty && !dates.contains(row.day) { return CheckInGiven(answer: .notYet) }
        return CheckInGiven(answer: .yes, countsAs: countsAs?.rawValue, doneOn: doneOn == row.day ? nil : doneOn)
    }
}

/// One row's answer on its way to the server. The same `actionId` goes with every try, so it never counts twice.
struct CheckInSend: Equatable, Codable, Identifiable, Sendable {
    let actionId: String
    let day: String
    let bubbleId: String
    let friendId: String
    let given: CheckInGiven

    var id: String { actionId }
    var rowId: String { CheckInRow.id(day: day, bubbleId: bubbleId, friendId: friendId) }
}

/// What came of sending one answer.
enum CheckInSent: Equatable, Sendable {
    case saved(stars: StarsNow)
    /// The server won't take it, now or later: the next check-in asks again if it's still open.
    case refused
    /// It never got there: it's sent again later, and so is every one after it.
    case failed
    /// The server got it and broke on it: it's sent again later, but the next one may go through now.
    case serverError
}

/// The stars after an answer: all of them, and this week's.
struct StarsNow: Equatable, Sendable {
    /// An answer that paid or took back stars says so, so Today's count moves at once. Its object is a `StarsNow`.
    static let moved = Notification.Name("StarsNow.moved")

    let total: Int
    let week: Int
}

/// Where the check-in comes from and its answers go: the API, or a stand-in in tests.
@MainActor protocol CheckInSource {
    /// Everything that waits for an answer, oldest first; nil when it couldn't be read.
    func waiting() async -> [CheckInRow]?
    func answer(_ send: CheckInSend) async -> CheckInSent
}

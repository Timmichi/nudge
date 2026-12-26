import Foundation
import NudgeUI

/// One thing nobody ticked off, for one friend on one day (specs/008-stars-streak, "The check-in"): a promise, or a
/// friend's due day.
struct CheckInRow: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case promise
        case dueDay = "due_day"
    }

    /// The day it was missed on ("2026-12-30").
    let day: String
    let bubbleId: String
    let friendId: String
    /// The friend's short name: "Leo", "Sam K.".
    let name: String
    var contactId: String? = nil
    let kind: Kind
    /// What you promised, as the server says it in the middle of a sentence.
    var promised = CheckInPromised.did("keep your promise")
    /// The repeating promise that made it: its missed dates share one question.
    var regularId: String? = nil
    /// Its answer, once one is saved.
    var given: CheckInGiven?

    var id: String { Self.id(day: day, bubbleId: bubbleId, friendId: friendId) }

    static func id(day: String, bubbleId: String, friendId: String) -> String {
        "\(day)/\(bubbleId.lowercased())/\(friendId.lowercased())"
    }
}

/// What was promised, mid-sentence: something you do ("call Mom"), or something that happens ("hotpot with Ingrid").
enum CheckInPromised: Equatable, Sendable {
    case did(String)
    case happened(String)
}

/// A row's answer, in the API's words.
enum CheckInAnswer: String, Sendable, CaseIterable {
    case yes, cancelled
    case notYet = "not_yet"
    case letGo = "let_go"
}

/// A row's saved answer, with what you did when it was a Yes to a due day.
struct CheckInGiven: Equatable, Sendable {
    let answer: CheckInAnswer
    var countsAs: CountsAs? = nil
}

/// One question on the sheet: a promise with all its friends, all the missed dates of one repeating promise, or a
/// friend's due day. The server counts "2 to answer" the same way.
struct CheckInQuestion: Identifiable, Equatable, Sendable {
    let id: String
    var rows: [CheckInRow]

    var kind: CheckInRow.Kind { rows[0].kind }

    /// The missed dates to tick, when a repeating promise has more than one; empty for one day.
    var dates: [String] {
        let days = Set(rows.map(\.day)).sorted()
        return kind == .promise && days.count > 1 ? days : []
    }

    /// Who it's about, each once.
    var friends: [CheckInRow] {
        rows.reduce(into: []) { all, row in if !all.contains(where: { $0.friendId == row.friendId }) { all.append(row) }
        }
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

    /// The saved answer the question shows; nil while a date or friend waits, or when they were answered differently.
    var saved: CheckInPick? {
        let given = rows.compactMap(\.given)
        guard given.count == rows.count, let first = given.first else { return nil }
        if Set(given.map(\.answer)).count == 1 {
            return CheckInPick(first.answer, countsAs: first.countsAs, dates: Set(dates), for: self)
        }
        let did = Set(rows.filter { $0.given?.answer == .yes }.map(\.day))
        let not = Set(rows.filter { $0.given?.answer == .notYet }.map(\.day))
        guard did.isDisjoint(with: not), did.union(not) == Set(dates) else { return nil }
        return CheckInPick(.yes, dates: did, for: self)
    }
}

/// What's picked for one question, saved with Save.
struct CheckInPick: Equatable, Sendable {
    let answer: CheckInAnswer
    /// What you did, on a Yes to a due day; nil until it's tapped.
    let countsAs: CountsAs?
    /// The dates you did, on a Yes to several.
    let dates: Set<String>
    /// One per row, made with the pick. Try again sends the same ones, so an answer counts once.
    let actionIds: [String: String]

    init(_ answer: CheckInAnswer, countsAs: CountsAs? = nil, dates: Set<String> = [], for question: CheckInQuestion) {
        self.answer = answer
        self.countsAs = countsAs
        self.dates = dates
        actionIds = Dictionary(question.rows.map { ($0.id, UUID().uuidString) }) { first, _ in first }
    }

    /// Yes still needs what you did, or the days you did it.
    func isReady(for question: CheckInQuestion) -> Bool {
        guard answer == .yes else { return true }
        return question.kind == .dueDay ? countsAs != nil : question.dates.isEmpty || !dates.isEmpty
    }

    /// The answer it gives one row: a date you didn't tick is a Not yet.
    func given(for row: CheckInRow, in question: CheckInQuestion) -> CheckInGiven {
        guard answer == .yes, !question.dates.isEmpty, !dates.contains(row.day) else {
            return CheckInGiven(answer: answer, countsAs: countsAs)
        }
        return CheckInGiven(answer: .notYet)
    }
}

/// One row's answer on its way to the server.
struct CheckInSend: Equatable, Sendable {
    let actionId: String
    let row: CheckInRow
    let given: CheckInGiven
}

/// What a sent answer came to.
enum CheckInSent: Equatable, Sendable {
    /// Saved, with your stars now, and the ids of the rows it took away.
    case saved(stars: StarsNow, closed: [String])
    /// The row doesn't wait any more, or the server refused the answer: read the check-in again.
    case notWaiting
    /// It didn't go through: "Couldn't save · Try again".
    case failed
}

/// All your stars and this week's, as the stars chip shows them.
struct StarsNow: Equatable, Sendable {
    let total: Int
    let week: Int
}

/// Where the check-in comes from: the server (`CheckInCalls`), or a stand-in in the tests.
@MainActor protocol CheckInSource {
    /// Everything waiting and everything answered today, oldest day first; nil when the read failed.
    func waiting() async -> [CheckInRow]?
    func answer(_ send: CheckInSend) async -> CheckInSent
}

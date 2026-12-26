import Foundation
import NudgeUI
import OpenAPIRuntime

/// The check-in's calls (specs/008-stars-streak, "The check-in"): GET /v1/check-in, and POST /v1/check-in/answers for
/// each row Save sends.
@MainActor struct CheckInCalls: CheckInSource {
    let api: Client

    func waiting() async -> [CheckInRow]? {
        guard case .ok(let ok) = try? await api.getCheckIn(), let body = try? ok.body.json else { return nil }
        // The server says what was promised mid-sentence only on the older list of the same rows.
        let old = body.days.flatMap { day in
            day.rows.map { ($0.day, $0.bubbleId, $0.friendId, $0.stillWant) }
                + day.answered.map { ($0.day, $0.bubbleId, $0.friendId, $0.stillWant) }
        }
        let promised = old.reduce(into: [String: CheckInPromised]()) { all, row in
            all[CheckInRow.id(day: row.0, bubbleId: row.1, friendId: row.2 ?? "")] = Self.promised(row.3)
        }
        return (body.questions ?? []).map { row in
            let kind: CheckInRow.Kind = row.kind == .promise ? .promise : .dueDay
            let given = (row.answer?.rawValue).flatMap(CheckInAnswer.init).map {
                CheckInGiven(
                    answer: $0,
                    countsAs: kind == .dueDay && $0 == .yes ? CountsAs(rawValue: row.countsAs.rawValue) : nil)
            }
            return CheckInRow(
                day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, name: row.shortName,
                contactId: row.contactId, kind: kind,
                promised: promised[CheckInRow.id(day: row.day, bubbleId: row.bubbleId, friendId: row.friendId)]
                    ?? .happened("“\(row.sentence)”"),
                regularId: row.regularId, given: given)
        }
    }

    /// "Still want to call Mom?" is something you do; "Still want hotpot with Ingrid?" is something that happens.
    static func promised(_ stillWant: String?) -> CheckInPromised? {
        guard let stillWant, stillWant.hasSuffix("?") else { return nil }
        let line = stillWant.dropLast()
        if line.hasPrefix("Still want to ") { return .did(String(line.dropFirst("Still want to ".count))) }
        if line.hasPrefix("Still want ") { return .happened(String(line.dropFirst("Still want ".count))) }
        return nil
    }

    func answer(_ send: CheckInSend) async -> CheckInSent {
        typealias Body = Operations.answerCheckIn.Input.Body.jsonPayload
        guard let answer = Body.answerPayload(rawValue: send.given.answer.rawValue) else { return .failed }
        let body = Body(
            actionId: send.actionId, bubbleId: send.row.bubbleId, friendId: send.row.friendId, day: send.row.day,
            answer: answer, countsAs: (send.given.countsAs?.rawValue).flatMap(Body.countsAsPayload.init))
        do {
            switch try await api.answerCheckIn(body: .json(body)) {
            case .ok(let ok):
                let saved = try ok.body.json
                return .saved(
                    stars: StarsNow(total: saved.starsNow.total, week: saved.starsNow.week),
                    closed: saved.closed.map {
                        CheckInRow.id(day: $0.day, bubbleId: $0.bubbleId, friendId: $0.friendId ?? "")
                    })
            // Sending a refused answer again can't help, so the check-in is read again.
            case .conflict, .badRequest: return .notWaiting
            case .notFound, .unauthorized, .undocumented: return .failed
            }
        } catch {
            return .failed
        }
    }
}

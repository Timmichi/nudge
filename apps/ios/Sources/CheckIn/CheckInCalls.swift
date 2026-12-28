import Foundation
import NudgeUI
import OpenAPIRuntime

/// The check-in's calls (specs/008-stars-streak, "The morning check-in"): GET /v1/check-in, and POST
/// /v1/check-in/answers for each answer Open Today sends.
@MainActor struct CheckInCalls: CheckInSource {
    let api: Client

    func waiting() async -> [CheckInRow]? {
        guard case .ok(let ok) = try? await api.getCheckIn(), let body = try? ok.body.json else { return nil }
        // The ones you answered today come too; a question answered once doesn't come back.
        return (body.questions ?? []).filter { $0.answer == nil }.map { row in
            CheckInRow(
                day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, name: row.shortName,
                contactId: row.contactId, kind: row.kind == .promise ? .promise : .dueDay, title: row.sentence,
                regularId: row.regularId)
        }
    }

    func answer(_ send: CheckInSend) async -> CheckInSent {
        typealias Body = Operations.answerCheckIn.Input.Body.jsonPayload
        guard let answer = Body.answerPayload(rawValue: send.given.answer.rawValue) else { return .refused }
        let body = Body(
            actionId: send.actionId, bubbleId: send.bubbleId, friendId: send.friendId, day: send.day, answer: answer,
            countsAs: send.given.countsAs.flatMap(Body.countsAsPayload.init), doneOn: send.given.doneOn)
        do {
            switch try await api.answerCheckIn(body: .json(body)) {
            case .ok(let ok):
                let stars = try ok.body.json.starsNow
                return .saved(stars: StarsNow(total: stars.total, week: stars.week))
            // Sending a refused answer again can't help.
            case .conflict, .badRequest, .notFound: return .refused
            case .undocumented(let status, _) where status >= 500: return .serverError
            case .unauthorized, .undocumented: return .failed
            }
        } catch {
            return .failed
        }
    }
}

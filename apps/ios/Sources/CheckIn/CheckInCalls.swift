import Foundation
import OpenAPIRuntime

/// The check-in's calls (specs/008-stars-streak, "The API"): GET and POST /v1/check-in.
@MainActor struct CheckInCalls: CheckInSource {
    let api: Client

    func waiting() async -> [CheckInDay]? {
        guard case .ok(let ok) = try? await api.getCheckIn(), let body = try? ok.body.json else { return nil }
        return body.days.map { day in
            CheckInDay(
                day: day.day, closesAt: day.closesAt,
                rows: day.rows.map { row in
                    CheckInRow(
                        day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, title: row.title,
                        kind: CheckInRow.Kind(rawValue: row.kind.rawValue) ?? .justInTime,
                        answers: row.answers.compactMap { CheckInAnswer(rawValue: $0.rawValue) },
                        needsAnswer: row.required)
                },
                streakAtRisk: day.streakAtRisk, streak: day.streak)
        }
    }

    func submit(actionId: String, answers: [CheckInStore.Sent]) async -> CheckInSubmitted {
        typealias Answer = Operations.submitCheckIn.Input.Body.jsonPayload.answersPayloadPayload
        let sent = answers.compactMap { sent -> Answer? in
            guard let answer = Answer.answerPayload(rawValue: sent.answer.rawValue) else { return nil }
            // After a No: Did it another day (with its day) and "Priya cancelled" are the server's; a new day is the
            // promise's own call after Submit, and Remind me saves nothing yet (F11).
            switch sent.stillWant {
            case .didItAnotherDay(let day?):
                return Answer(
                    bubbleId: sent.bubbleId, friendId: sent.friendId, answer: answer, after: .another_day, doneOn: day)
            case .friendCancelled:
                return Answer(
                    bubbleId: sent.bubbleId, friendId: sent.friendId, answer: answer, after: .friend_cancelled)
            default:
                return Answer(bubbleId: sent.bubbleId, friendId: sent.friendId, answer: answer)
            }
        }
        do {
            switch try await api.submitCheckIn(body: .json(.init(actionId: actionId, answers: sent))) {
            // A day already settled can come back with no result, only stars: still settled.
            case .ok: return .settled
            case .conflict: return .reload
            case .badRequest, .notFound, .unauthorized, .undocumented: return .failed
            }
        } catch {
            return .failed
        }
    }
}

/// A new day picked under a No, as one POST /bubbles/:id/new-day: the friends on this promise who picked this day (nil
/// on a promise to yourself, which makes up your own part).
struct NewDayAsk: Equatable {
    let bubbleId: String
    let day: String
    let friendIds: [String]?

    /// Per promise and day, in the order sent: Priya on Monday and Noah on Tuesday are two promises, both on Monday
    /// one with the two of them, and a friend left on Skip is on none (specs/008-stars-streak, "The API").
    static func from(_ sent: [CheckInStore.Sent]) -> [NewDayAsk] {
        var asks: [NewDayAsk] = []
        for answer in sent {
            guard case .pickNewDay(let day?) = answer.stillWant else { continue }
            let friends = answer.friendId.map { [$0] }
            if let at = asks.firstIndex(where: { $0.bubbleId == answer.bubbleId && $0.day == day }) {
                let both = (asks[at].friendIds ?? []) + (friends ?? [])
                asks[at] = NewDayAsk(bubbleId: answer.bubbleId, day: day, friendIds: both.isEmpty ? nil : both)
            } else {
                asks.append(NewDayAsk(bubbleId: answer.bubbleId, day: day, friendIds: friends))
            }
        }
        return asks
    }
}

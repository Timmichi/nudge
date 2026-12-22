import Foundation
import OpenAPIRuntime

/// The check-in's calls (specs/008-stars-streak, "The API"): GET /v1/check-in, and POST /v1/check-in/answers per tap.
@MainActor struct CheckInCalls: CheckInSource {
    let api: Client

    func waiting() async -> [CheckInDay]? {
        guard case .ok(let ok) = try? await api.getCheckIn(), let body = try? ok.body.json else { return nil }
        return body.days.map { day in
            let waiting = day.rows.map { row in
                CheckInRow(
                    day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, title: row.title,
                    kind: CheckInRow.Kind(rawValue: row.kind.rawValue) ?? .justInTime,
                    answers: row.answers.compactMap { CheckInAnswer(rawValue: $0.rawValue) },
                    needsAnswer: row.required, stillWant: row.stillWant)
            }
            let answered = day.answered.map { row in
                CheckInRow(
                    day: row.day, bubbleId: row.bubbleId, friendId: row.friendId, title: row.title,
                    kind: CheckInRow.Kind(rawValue: row.kind.rawValue) ?? .justInTime,
                    answers: row.answers.compactMap { CheckInAnswer(rawValue: $0.rawValue) },
                    needsAnswer: row.required,
                    given: Self.given(
                        row.answer.rawValue, after: row.after?.rawValue, doneOn: row.doneOn, newDay: row.newDay,
                        stars: row.stars.kind + row.stars.keptYourWord), stillWant: row.stillWant)
            }
            return CheckInDay(
                day: day.day, closesAt: day.closesAt, rows: answered + waiting, streakAtRisk: day.streakAtRisk,
                streak: day.streak, standing: CheckInStanding(rawValue: day.standing.rawValue) ?? .open)
        }
    }

    func answer(_ tap: CheckInTap) async -> CheckInTapped {
        typealias Body = Operations.answerCheckIn.Input.Body.jsonPayload
        guard let answer = Body.answerPayload(rawValue: tap.answer.rawValue) else { return .failed }
        var body = Body(
            actionId: tap.actionId, bubbleId: tap.row.bubbleId, friendId: tap.row.friendId, day: tap.row.day,
            answer: answer)
        switch tap.then {
        case .pickNewDay(let day?): (body.after, body.newDay) = (.new_day, day)
        case .didItAnotherDay(let day?): (body.after, body.doneOn) = (.another_day, day)
        case .remindMe: body.after = .remind_me
        case .friendCancelled: body.after = .friend_cancelled
        case .pickNewDay(nil), .didItAnotherDay(nil), .skip, nil: break
        }
        do {
            switch try await api.answerCheckIn(body: .json(body)) {
            case .ok(let ok):
                let saved = try ok.body.json
                let given = Self.given(
                    saved.row.answer.rawValue, after: saved.row.after?.rawValue, doneOn: saved.row.doneOn,
                    newDay: saved.row.newDay, stars: saved.stars.kind + saved.stars.keptYourWord)
                guard let given else { return .failed }
                let closed = saved.closed.map {
                    CheckInRow.id(day: $0.day, bubbleId: $0.bubbleId, friendId: $0.friendId)
                }
                return .saved(
                    given, stars: StarsNow(total: saved.starsNow.total, week: saved.starsNow.week), closed: closed,
                    standing: CheckInStanding(rawValue: saved.standing.rawValue) ?? .open)
            // 400: the pick no longer fits (a day out of range after 3 AM); sending it again can't help, so the
            // check-in is read again (/code-review).
            case .conflict, .badRequest: return .notWaiting
            case .notFound, .unauthorized, .undocumented: return .failed
            }
        } catch {
            return .failed
        }
    }

    /// A saved answer in the app's words: after a No, what was picked under it.
    static func given(_ answer: String, after: String?, doneOn: String?, newDay: String?, stars: Int) -> CheckInGiven? {
        guard let answer = CheckInAnswer(rawValue: answer) else { return nil }
        let then: StillWant? =
            switch after {
            case "another_day": .didItAnotherDay(doneOn)
            case "new_day": .pickNewDay(newDay)
            case "remind_me": .remindMe
            case "friend_cancelled": .friendCancelled
            default: nil
            }
        return CheckInGiven(answer: answer, then: then, stars: stars)
    }
}

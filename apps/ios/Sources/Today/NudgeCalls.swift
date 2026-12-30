import Foundation
import OpenAPIRuntime

/// Answering a nudge: Skip, or a promise. Each answers the change Undo takes back; the action's id makes a resend
/// change nothing.
enum NudgeCalls {
    /// POST /bubbles/:id/skip: a just-in-time or birthday nudge, for good, at no cost.
    static func skip(_ api: Client, id: String, actionId: String, madeAt: Date) async -> Saving.Answer<String> {
        do {
            switch try await api.skipNudge(path: .init(id: id), body: .json(.init(actionId: actionId, madeAt: madeAt)))
            {
            case .ok(let ok): return .saved(try ok.body.json.changeId)
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/promise: the nudge becomes your promise on that day, with the card's words. Answers the
    /// promise as the server holds it: one an earlier try already made keeps that try's fields.
    /// A nudge promised: the promise as the server holds it, and its change for Undo (nil for one made before Undo
    /// could take it back, or answered after an Undo).
    struct Promised: Equatable, Sendable {
        let promise: PromiseItem
        let changeId: String?
    }

    /// `actionId`: this tap's id, the same on every try, so a resend answers the same change.
    static func promise(
        _ api: Client, id: String, actionId: String, _ fields: PromiseCalls.Fields, madeAt: Date
    ) async -> Saving.Answer<Promised> {
        typealias Body = Operations.promiseNudge.Input.Body.jsonPayload
        let details = fields.details.trimmingCharacters(in: .whitespacesAndNewlines)
        // The API's kinds are the same seven words as CountsAs's.
        guard let kind = Body.countsAsPayload(rawValue: fields.countsAs.rawValue) else {
            return .refused("bad_request")
        }
        let body = Body(
            day: fields.day, time: fields.time,
            partOfDay: fields.partOfDay.flatMap { .init(rawValue: $0.rawValue) },
            text: fields.text.trimmingCharacters(in: .whitespacesAndNewlines), details: details, countsAs: kind,
            place: fields.sentPlace, actionId: actionId, madeAt: madeAt)
        do {
            switch try await api.promiseNudge(path: .init(id: id), body: .json(body)) {
            case .ok(let ok):
                let answer = try ok.body.json
                guard let made = PromiseItem(answer.value1) else { return .refused(Saving.unreadable) }
                // One made already and since called off (another device) isn't this promise.
                guard made.state == "open" else { return .refused("not_open") }
                return .saved(Promised(promise: made, changeId: answer.value2.changeId))
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

/// One tap on Promise: what it sends, the same on every try.
@MainActor final class PromiseTap {
    let actionId = UUID().uuidString
    /// The words as the nudge's sheet shows them; what's sent, once it goes.
    private(set) var fields: PromiseCalls.Fields
    /// When it first went, for Undo's window: not the tap, as a change from the sheet goes before it.
    private(set) var sentAt = ContinuousClock.now
    private let edits: InPlaceEdits?
    private var sent = false

    init(_ nudge: TodayBoard.Item, day: String, edits: InPlaceEdits?) {
        self.edits = edits
        fields = PromiseCalls.Fields(
            text: nudge.title, details: nudge.nudge?.details ?? "", countsAs: nudge.editableCountsAs, day: day,
            time: nil, place: "", friendIds: nudge.friends.map(\.id))
        takeWords()
    }

    /// Called once the sheet's change has settled: words the server refused are gone from the sheet, and aren't sent;
    /// one that couldn't be saved isn't lost.
    func send() -> PromiseCalls.Fields {
        if !sent {
            sent = true
            sentAt = .now
            takeWords()
        }
        return fields
    }

    private func takeWords() {
        guard let words = edits?.shown else { return }
        (fields.text, fields.details, fields.countsAs) = (words.text, words.details, words.countsAs)
    }
}

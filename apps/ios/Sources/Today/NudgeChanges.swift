import Foundation
import NudgeUI

/// Changing a nudge's idea (specs/006-nudges, flow 4): your own words, saved (it stays a nudge, in your words); or a
/// new idea from Nudge, rolling the dice (rhythm nudges only, 3 each).
extension NudgeCalls {
    /// How to roll: the six ways on the dice's menu (frame `Sheet/rhythm-nudge · reroll menu`).
    enum Reroll: Equatable {
        case likeThis, whatNudgeKnows, surprise, challenge
        /// "Make it a…" call, text, meet up…
        case makeIt(CountsAs)
        /// "Tell Nudge what you want…", in your words (up to 300 characters).
        case tell(String)
    }

    /// The most characters "Tell Nudge" sends, as the server checks it.
    static let toldLimit = 300

    /// POST /bubbles/:id/reroll. `actionId` makes a resend answer the same new idea instead of rolling again.
    static func reroll(_ api: Client, id: String, actionId: String, _ how: Reroll) async -> Saving.Answer<Saving.Saved>
    {
        typealias Body = Operations.rerollNudge.Input.Body.jsonPayload
        var body = Body(actionId: actionId, how: .like_this)
        switch how {
        case .likeThis: body.how = .like_this
        case .whatNudgeKnows: body.how = .what_nudge_knows
        case .surprise: body.how = .surprise
        case .challenge: body.how = .challenge
        case .makeIt(let kind):
            // The API's kinds are the same seven words as CountsAs's.
            guard let kind = Body.kindPayload(rawValue: kind.rawValue) else { return .refused("bad_request") }
            body.how = .make_it
            body.kind = kind
        case .tell(let words):
            body.how = .tell
            body.words = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(toldLimit))
        }
        do {
            switch try await api.rerollNudge(path: .init(id: id), body: .json(body)) {
            case .ok: return .saved(.init())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .serviceUnavailable(let no): return .refused((try? no.body.json.error.rawValue) ?? "nudge_unavailable")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

extension TodayStore {
    /// Rolls the dice on a rhythm nudge; Today, read again, shows Nudge's new idea. Answers nil once it went through,
    /// else the words the sheet shows. A lost answer is sent again with the same action id, so it's never two rolls.
    func reroll(_ id: String, _ how: NudgeCalls.Reroll) async -> String? {
        let actionId = UUID().uuidString
        let answer = await Saving.send("Reroll", pause: retryPause, clock: clock) { [api] in
            await NudgeCalls.reroll(api, id: id, actionId: actionId, how)
        }
        // Read again either way: the rolls left and "More rerolls at 3 AM" may have changed.
        await load()
        switch answer {
        case .saved: return nil
        case .refused(let reason): return Self.rerollWhy(reason)
        case .failed: return Self.rerollWhy("failed")
        }
    }

    /// Saves your own words on a nudge (What, Details, Counts as). Answers nil once saved, else the words to show.
    func change(_ id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields) async -> String? {
        let actionId = UUID().uuidString
        let answer = await Saving.send("Change", pause: retryPause, clock: clock) { [api] in
            await PromiseCalls.change(api, id: id, actionId: actionId, from: before, to: after)
        }
        await load()
        switch answer {
        case .saved: return nil
        case .refused("not_open"): return "Couldn't save that. It was already answered."
        case .refused: return "Couldn't save that."
        case .failed: return "Couldn't save · Try again"
        }
    }

    /// A roll that didn't go through, in the spec's words (specs/006-nudges, "When a call fails"). The roll isn't used.
    nonisolated static func rerollWhy(_ reason: String) -> String {
        switch reason {
        case "daily_limit": "More rerolls at 3 AM"
        case "no_rerolls_left": "No rerolls left on this one"
        case "not_open": "It was already answered."
        case "not_rhythm": "Only a rhythm nudge can be rerolled."
        // nudge_unavailable (Nudge's AI down or capped), no answer at all, or anything else.
        default: "Couldn't reroll · Try again"
        }
    }
}

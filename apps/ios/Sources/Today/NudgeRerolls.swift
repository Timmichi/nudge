import Foundation
import NudgeUI

/// Rolling the dice on a rhythm nudge (specs/006-nudges, flow 4): a new idea from Nudge, 3 rolls each.
extension NudgeCalls {
    /// How to roll: the six ways on the dice's menu (frame `Sheet/rhythm-nudge · reroll menu`).
    enum Reroll: Equatable {
        case likeThis, whatNudgeKnows, surprise, challenge
        /// "Make it a…" call, text, meet up…
        case makeIt(CountsAs)
        /// "Tell Nudge what you want…", in your words (up to 300 characters).
        case tell(String)
    }

    /// The most characters "Tell Nudge" sends, as the server counts them (UTF-16 units, JavaScript's length).
    static let toldLimit = 300

    /// Your words for Tell Nudge, trimmed and cut to the server's limit without splitting a letter: "é" typed as e
    /// and an accent counts 2.
    static func told(_ words: String) -> String {
        var kept = ""
        for letter in words.trimmingCharacters(in: .whitespacesAndNewlines) {
            guard kept.utf16.count + letter.utf16.count <= toldLimit else { break }
            kept.append(letter)
        }
        return kept
    }

    /// POST /bubbles/:id/reroll. `actionId` makes a resend answer the same new idea instead of rolling again.
    static func reroll(_ api: Client, id: String, actionId: String, _ how: Reroll) async
        -> Saving.Answer<
            TodayBoard.Words
        >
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
            body.words = told(words)
        }
        do {
            switch try await api.rerollNudge(path: .init(id: id), body: .json(body)) {
            case .ok(let ok):
                let rolled = try ok.body.json
                let bubble = rolled.bubble
                // A kind this build doesn't know reads as Meet up, as on the card (TodayBoard.Item.editableCountsAs).
                return .saved(
                    .init(
                        text: bubble.text, details: bubble.details,
                        countsAs: CountsAs(rawValue: bubble.countsAs.rawValue) ?? .meetUp, stars: bubble.stars,
                        yours: false, rerollsLeft: rolled.rerollsLeft))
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
    /// `rolled` runs as the new idea shows, before Today is read again: the sheet drops its draft there, not after.
    func reroll(_ id: String, _ how: NudgeCalls.Reroll, rolled: () -> Void = {}) async -> String? {
        let name = board?.item(id)?.friendName ?? "them"
        guard rolling == nil else { return Self.rerollWhy("rolling", for: name) }
        rolling = id
        defer { rolling = nil }
        // A roll replaces the words, yours included (spec F5): a save from the sheet still out lands first, and once
        // the roll goes through the sheet's changes go, so no late answer or Try again can bring older words back over
        // it. A roll that doesn't go through keeps them, with their Try again.
        if let edits = inPlace[id] { await edits.settle() }
        let roll = PendingRoll(id: id, how: how, actionId: UUID().uuidString)
        // The same roll after one whose outcome isn't known goes with its action id: a resend, never a second roll.
        let actionId = pendingRoll.flatMap { $0.id == id && $0.how == how ? $0.actionId : nil } ?? roll.actionId
        pendingRoll = nil
        let answer = await Saving.send("Reroll", pause: retryPause, clock: clock) { [api] in
            await NudgeCalls.reroll(api, id: id, actionId: actionId, how)
        }
        switch answer {
        case .saved(let words):
            dropEdits(of: id)
            dropDrafts(of: id)
            show(id, words: words)
            rolled()
        case .failed, .refused(Saving.unreadable):
            pendingRoll = PendingRoll(id: id, how: how, actionId: actionId)
        case .refused("no_consent"): rollWaitingOnConsent = (id, how)
        case .refused: break
        }
        // Read again either way: the rolls left and "More ideas at 3 AM" may have changed.
        await load()
        switch answer {
        case .saved: return nil
        // No words for no_consent: the sheet shows the consent sheet instead.
        case .refused("no_consent"): return nil
        case .refused(let reason): return Self.rerollWhy(reason, for: name)
        case .failed: return Self.rerollWhy("failed", for: name)
        }
    }

    /// Allow on the consent sheet: saved, then the roll it stopped goes again. Answers nil once it went through, else
    /// the words the sheet shows.
    func allowRoll() async -> String? {
        guard let waiting = rollWaitingOnConsent, !allowingRoll else { return nil }
        allowingRoll = true
        let answer = await Saving.send("Consent", pause: retryPause, clock: clock) { [api] in
            await ChatCalls.consent(api, allow: true)
        }
        allowingRoll = false
        rollWaitingOnConsent = nil
        guard case .saved = answer else { return Self.rerollWhy("failed", for: "them") }
        return await reroll(waiting.id, waiting.how)
    }

    /// Not now: Nudge's AI stays off, and the nudge stays as it was, with no error.
    func notNowRoll() async {
        guard rollWaitingOnConsent != nil else { return }
        rollWaitingOnConsent = nil
        _ = await ChatCalls.consent(api, allow: false)
    }

    /// At the day's limit: reads Today again (the limit lifts at 3 AM, maybe while the sheet was open) and answers
    /// whether it still holds.
    func stillPaused() async -> Bool {
        await load()
        return board?.rerollsPaused == true
    }

    /// A roll sent with no answer, or none that could be read: it may have gone through.
    struct PendingRoll: Equatable, Sendable {
        let id: String
        let how: NudgeCalls.Reroll
        let actionId: String
    }

    /// A roll that didn't go through, in the spec's words (specs/006-nudges, "When a call fails"). The roll isn't used.
    nonisolated static func rerollWhy(_ reason: String, for name: String) -> String {
        switch reason {
        case "daily_limit": "More ideas at 3 AM"
        case "no_rerolls_left": "No more ideas for \(name) this time"
        // not_rhythm: it became a promise, so there's nothing left to roll.
        case "not_open", "not_rhythm": "It was already answered."
        case "rolling": "Still rolling…"
        // nudge_unavailable (Nudge's AI down or capped), no answer at all, or anything else.
        default: "Couldn't get another idea · Try again"
        }
    }
}

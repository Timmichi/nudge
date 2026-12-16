import Foundation
import NudgeUI

/// Changing a nudge's idea (specs/006-nudges, flow 4): your own words, saved; it stays a nudge, in your words.
extension TodayStore {
    /// Saves your own words on a nudge (What, Details, Counts as). Answers nil once saved, else the words to show.
    func change(_ id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields) async -> String? {
        let actionId = UUID().uuidString
        let answer = await Saving.send("Change", pause: retryPause, clock: clock) { [api] in
            await PromiseCalls.changed(api, id: id, actionId: actionId, from: before, to: after)
        }
        // The nudge as the server now has it (newer words from elsewhere included, and the stars its kind is worth).
        if case .saved(let saved) = answer {
            let bubble = saved.bubble
            show(
                id,
                words: .init(
                    text: bubble.text, details: bubble.details,
                    countsAs: CountsAs(rawValue: bubble.countsAs.rawValue) ?? after.countsAs, stars: bubble.stars,
                    yours: bubble.text != before.text || board?.item(id)?.nudge?.yours == true))
        }
        await load()
        switch answer {
        case .saved: return nil
        // An answer that couldn't be read may well have saved: Today, read again, says whether it did.
        case .refused(Saving.unreadable): return shows(id, before, after) ? nil : "Couldn't save · Try again"
        case .refused("not_open"): return "Couldn't save that. It was already answered."
        case .refused: return "Couldn't save that."
        case .failed: return "Couldn't save · Try again"
        }
    }

    /// Whether Today shows the nudge with what the save changed (trimmed, as sent); the rest may have changed
    /// elsewhere.
    private func shows(_ id: String, _ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) -> Bool {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let item = board?.item(id) else { return false }
        return (trim(after.text) == trim(before.text) || item.title == trim(after.text))
            && (trim(after.details) == trim(before.details) || item.nudge?.details == trim(after.details))
            && (after.countsAs == before.countsAs || item.countsAs == after.countsAs)
    }
}

/// Your changes to a nudge's words, field by field (nil: not touched). A field you haven't touched follows the nudge
/// as Today reads it, so a title changed on another device isn't sent back when you change only Details; a field
/// typed back to the nudge's own is no change.
struct NudgeEdit: Equatable {
    var text: String?
    var details: String?
    var countsAs: CountsAs?

    var isEmpty: Bool { text == nil && details == nil && countsAs == nil }

    func applied(to fields: PromiseCalls.Fields) -> PromiseCalls.Fields {
        var fields = fields
        if let text { fields.text = text }
        if let details { fields.details = details }
        if let countsAs { fields.countsAs = countsAs }
        return fields
    }
}

extension TodayBoard {
    /// A nudge's idea as saved: your words, or a roll's (with the rolls it leaves).
    struct Words: Equatable, Sendable {
        let text: String
        let details: String
        let countsAs: CountsAs
        var stars: Int?
        var yours = true
        var rerollsLeft: Int?
    }

    /// Today's open bubble with this id.
    func item(_ id: String) -> Item? { days.first?.open.first { $0.id == id } }

    /// This board with one nudge's words changed.
    func with(_ id: String, _ words: Words) -> TodayBoard {
        TodayBoard(
            hasFriends: hasFriends,
            days: days.map { day in
                Day(
                    date: day.date, name: day.name,
                    open: day.open.map { item in
                        guard item.id == id, let nudge = item.nudge else { return item }
                        return Item(
                            id: item.id, kind: item.kind, label: item.label, title: words.text, line: item.line,
                            stars: words.stars ?? item.stars, countsAs: words.countsAs, friends: item.friends,
                            promise: item.promise,
                            nudge: Nudge(
                                details: words.details, day: nudge.day, yours: words.yours,
                                rerollsLeft: words.rerollsLeft ?? nudge.rerollsLeft, notToday: nudge.notToday),
                            renewsRhythmFor: item.renewsRhythmFor)
                    }, faces: day.faces, done: day.done, total: day.total)
            }, rerollsPaused: rerollsPaused)
    }
}

extension TodayStore {
    /// The renewed rhythm's line, once the done pill's Undo is gone (never over it, so at most two pills: the done
    /// pill and Kept your word), for 3 s (specs/006-nudges, decision 3); not after an Undo, which took the renewal
    /// back, nor when another pill has taken its place, nor once you've left Today (`leftToday`).
    ///
    /// When the rhythm nudge that floated off had your own words, the line is the top of a sheet instead, asking once
    /// "Still want to do this?" (the final Sheet/rhythm-kept · still want to?); with another sheet open, just the line.
    func showRenewed(_ renewed: [PromiseCalls.Renewed], stillWant: PromiseCalls.StillWant? = nil) {
        guard onToday, let words = Self.renewedWords(renewed) else { return }
        let undone = undos
        let shown = pillsShown
        renewing = Task {
            do { try await clock.sleep(for: NudgeMotion.undoWindow) } catch { return }
            guard !Task.isCancelled, undos == undone, pillsShown == shown else { return }
            if let stillWant, sheet == nil, let friend = renewed.first(where: { $0.friendId == stillWant.friendId }) {
                let contactId = board?.days.lazy.flatMap(\.faces).first { $0.friendID == friend.friendId }?.contactId
                sheet = .stillWantNudge(
                    StillWantNudge(
                        bubbleId: stillWant.bubbleId, renewed: words, text: stillWant.text,
                        friend: PromiseItem.Friend(
                            id: friend.friendId, shortName: friend.name, contactId: contactId, state: "open")))
            } else {
                show(.renewed(words), shownFor: .seconds(3))
            }
        }
    }

    /// Today closed (another tab): a renewed rhythm's line still waiting isn't shown (the spec: "leaving Today first
    /// skips it").
    func leftToday() {
        onToday = false
        renewing?.cancel()
    }

    /// "Rhythm with Noah renewed · next due Dec 16"; for two or more, "Rhythms with Noah & Sam renewed".
    nonisolated static func renewedWords(_ renewed: [PromiseCalls.Renewed]) -> String? {
        guard let first = renewed.first else { return nil }
        if renewed.count > 1 {
            return "Rhythms with \(PromiseItem.joined(renewed.map(\.name))) renewed"
        }
        guard let next = first.nextDueOn else { return "Rhythm with \(first.name) renewed" }
        return
            "Rhythm with \(first.name) renewed · next due \(LocalDay.words(next, .dateTime.month(.abbreviated).day()))"
    }
}

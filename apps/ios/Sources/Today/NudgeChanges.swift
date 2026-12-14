import Foundation
import NudgeUI

/// Changing a nudge's idea (specs/006-nudges, flow 4): your own words, saved; it stays a nudge, in your words.
extension TodayStore {
    /// Saves your own words on a nudge (What, Details, Counts as). Answers nil once saved, else the words to show.
    func change(_ id: String, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields) async -> String? {
        let actionId = UUID().uuidString
        let answer = await Saving.send("Change", pause: retryPause, clock: clock) { [api] in
            await PromiseCalls.change(api, id: id, actionId: actionId, from: before, to: after)
        }
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if case .saved = answer {
            show(id, words: .init(text: trim(after.text), details: trim(after.details), countsAs: after.countsAs))
        }
        await load()
        switch answer {
        case .saved: return nil
        // An answer that couldn't be read may well have saved: Today, read again, says whether it did.
        case .refused(Saving.unreadable): return shows(id, after) ? nil : "Couldn't save · Try again"
        case .refused("not_open"): return "Couldn't save that. It was already answered."
        case .refused: return "Couldn't save that."
        case .failed: return "Couldn't save · Try again"
        }
    }

    /// Whether Today shows the nudge with these words, as a save sends them (trimmed).
    private func shows(_ id: String, _ fields: PromiseCalls.Fields) -> Bool {
        let trim = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let item = board?.days.first?.open.first(where: { $0.id == id }) else { return false }
        return item.title == trim(fields.text) && item.nudge?.details == trim(fields.details)
            && item.countsAs == fields.countsAs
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
        var yours = true
        var rerollsLeft: Int?
    }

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
                            stars: item.stars, countsAs: words.countsAs, friends: item.friends, promise: item.promise,
                            nudge: Nudge(
                                details: words.details, day: nudge.day, yours: words.yours,
                                rerollsLeft: words.rerollsLeft ?? nudge.rerollsLeft, notToday: nudge.notToday))
                    }, faces: day.faces, done: day.done, total: day.total)
            }, rerollsPaused: rerollsPaused)
    }
}

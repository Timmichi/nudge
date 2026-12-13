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

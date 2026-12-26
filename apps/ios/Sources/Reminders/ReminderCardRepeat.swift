import NudgeUI
import SwiftUI

/// Repeats on the reminder card (specs/016-repeats, rules 1 and 4): how it repeats as saved, what ✓ kept until the card
/// is saved, and the tray while it's open.
struct ReminderCardRepeat: Equatable {
    /// How it repeats now, in words; nil when it doesn't.
    let saved: String?
    /// "Done 5 of the last 7 days", as the card opened: read later, the row would grow.
    let history: String?
    var tray: RepeatEdit?
    private(set) var picked: RepeatEdit?
    /// Its row was tapped, and how it repeats is still being read.
    var loading = false
    /// Never on one that repeats: "Stop repeating “Take vitamins”?" is open.
    var stopping = false

    init(saved: String? = nil, history: String? = nil) {
        self.saved = saved
        self.history = history
    }

    /// Once the card is saved.
    var repeats: Bool { saved != nil || picked != nil }

    var line: RepeatsLine {
        RepeatsLine(value: (tray ?? picked)?.words ?? saved ?? "Never", history: history, lit: tray != nil)
    }

    /// ✓: kept for Save reminder. Never on one that repeats is Stop repeating, which asks.
    mutating func keep() {
        guard var edit = tray else { return }
        edit.settle()
        tray = nil
        if edit.pick == nil, saved != nil {
            stopping = true
        } else {
            picked = edit.changed ? edit : nil
        }
    }

    /// The card's day changed: a repeat not saved yet starts on it.
    mutating func moved(to day: String) {
        if saved == nil { picked = picked?.moved(to: day) }
    }

    /// The server's words for what ✓ kept.
    mutating func answered(_ preview: RegularCalls.Preview) { picked?.answered(preview) }
}

extension PromiseCalls.RepeatDates {
    /// How it's going (rule 4): "Done 5 of the last 7 days" for Every day, "Done 3 of the last 4 times" for any other.
    /// nil until it has come twice.
    var history: String? {
        guard let recent, recent.of > 1 else { return nil }
        return "Done \(recent.done) of the last \(recent.of) \(pick.every == .day ? "days" : "times")"
    }
}

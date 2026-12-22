import Foundation

/// How a reminder's tick feels and sounds, the motion prototype's (`completeReminder`, Tim, 2026-12-22): ticking
/// several in a row climbs a scale, in both the haptic and the bell; a pause of 4 seconds starts again at the bottom.
@MainActor final class ReminderFeedback {
    static let shared = ReminderFeedback()
    private var chime = ReminderChime()

    func ticked() {
        let step = chime.ticked(at: .now)
        DoneHaptics.shared.play(.starLanded(step + 3))
        ReminderSound.shared.ticked(step: step)
    }

    /// A swipe crossed the line, either way: the row will tick or delete if let go.
    func crossedLine() {
        DoneHaptics.shared.play(.click)
        ReminderSound.shared.crossedLine()
    }

    func deleted() {
        DoneHaptics.shared.play(.setAside)
        ReminderSound.shared.deleted()
    }
}

/// Which step of the climbing scale a tick plays: one up from the last tick if that was under 4 seconds ago, else the
/// bottom; the scale has 8 notes.
struct ReminderChime {
    private var step = 0
    private var last: Date?

    mutating func ticked(at now: Date) -> Int {
        let inARow = last.map { now.timeIntervalSince($0) < 4 } ?? false
        step = inARow ? min(step + 1, 7) : 0
        last = now
        return step
    }
}

import NudgeUI

/// Where the tour of Today is, and what Nudge says there (specs/019-first-setup, "Screen 10"). Each step waits for you to
/// do it.
struct Tour: Equatable {
    enum Step { case bubble, days, reminders, ask, end }

    private(set) var step = Step.bubble
    /// The bubble was tapped.
    private var almost = false
    private var dropped: HoldAction?
    /// The day showing, counted from today.
    private var day = 0

    var didIt: Bool { dropped?.role == .done }
    var promised: Bool { dropped == .promise }
    /// As on the real Today, a promised bubble stays; one done or skipped goes.
    var showsBubble: Bool { dropped == nil || promised }

    mutating func tappedBubble() { almost = true }

    mutating func dropped(on action: HoldAction) {
        dropped = action
        if step == .bubble { step = .days }
    }

    mutating func showed(day: Int) {
        let cameBack = self.day != 0 && day == 0
        self.day = day
        if step == .days, cameBack { step = .reminders }
    }

    mutating func closedReminders() { if step == .reminders { step = .ask } }

    mutating func asked() { if step == .ask { step = .end } }

    /// - Parameter voiceOver: it's on, so bubbles are answered with their actions and days are picked from the row.
    func words(voiceOver: Bool = false) -> String {
        if day > 0, step == .bubble || step == .days {
            return (day == 1 ? "That's tomorrow. " : "That's a later day. ")
                + (voiceOver ? "Pick today to go back." : "Swipe back to today.")
        }
        return switch step {
        case .bubble where voiceOver:
            "Find the bubble, swipe up or down for its actions, then double tap one. This one's only practice."
        case .bubble where almost: "Almost. Hold it for a moment, then drag it onto an action."
        case .bubble: "Hold the bubble, then drag it onto an action. This one's only practice."
        case .days:
            [did, voiceOver ? "Now pick tomorrow in the row of days." : "Now swipe sideways to see tomorrow."]
                .compactMap(\.self).joined(separator: " ")
        case .reminders: "Things you decide to do wait in your reminders. Tap to open them."
        case .ask: "Stuck? Ask me here."
        case .end: "That's all you need."
        }
    }

    /// What the action you picked does.
    private var did: String? {
        switch dropped?.role {
        case .done: "Did it marks it done."
        case .commit: "Promise means you'll do it today."
        case .aside: "Skip clears it, no hard feelings."
        case nil: nil
        }
    }
}

import NudgeUI

/// How it stands with a friend (specs/008-stars-streak, "The tag"), as the server works it out. The app only picks the
/// words around it.
struct FriendStanding: Equatable {
    let tag: FriendTag.State
    /// 0 while they aren't waiting.
    let daysLate: Int
    /// The next due day, or the one that passed ("YYYY-MM-DD"); nil with no rhythm or on a break.
    let dueOn: String?

    init(tag: FriendTag.State, daysLate: Int = 0, dueOn: String? = nil) {
        self.tag = tag
        self.daysLate = daysLate
        self.dueOn = dueOn
    }

    init(_ standing: Components.Schemas.Friend.standingPayload) {
        let tag: FriendTag.State =
            switch standing.tag {
            case .caught_up: .caughtUp
            case .due: .due
            case .drifting: .drifting
            case .far_away: .farAway
            case .on_break: .onBreak
            }
        self.init(tag: tag, daysLate: standing.daysLate, dueOn: standing.dueOn)
    }

    /// "1 day late", "4 days late"; nil while they aren't waiting.
    var late: String? {
        daysLate > 0 ? "\(daysLate) \(daysLate == 1 ? "day" : "days") late" : nil
    }
}

extension FriendItem {
    /// The one line on their row (board "Friends · Who needs you"): "4 days late", "Every week" beside a Due tag, "Due
    /// Tue, Jan 5", "Back Mon, Jan 11". With no day to name, `statusLine`, as from a server that doesn't send how it
    /// stands yet.
    var rowLine: String {
        guard let standing else { return statusLine }
        // Someone on a break can still be waiting on a promise you missed, and that pauses the flame.
        if let late = standing.late { return late }
        if standing.tag == .onBreak { return breakLine }
        if standing.tag == .due { return Rhythm.words(rhythmDays) }
        return standing.dueOn.map { "Due \(Self.day($0))" } ?? statusLine
    }

    /// The server's own line ("Caught up Dec 3"), with "No due day" for its "No rhythm".
    private var statusLine: String { status == "No rhythm" ? "No due day" : status }

    /// The line under their name on their page (board "Leo's page"): "Every 2 weeks · 1 day late", "Every week · due
    /// Tue, Jan 5".
    var pageLine: String {
        guard let standing else { return status }
        let rhythm = Rhythm.words(rhythmDays)
        if let late = standing.late { return "\(rhythm) · \(late)" }
        if standing.tag == .onBreak { return breakLine }
        if standing.tag == .due { return "\(rhythm) · due today" }
        return standing.dueOn.map { "\(rhythm) · due \(Self.day($0))" } ?? rhythm
    }

    /// When their break ends, also while they're waiting on you: "Back Mon, Jan 11".
    var breakLine: String { onBreak?.until.map { "Back \(Self.day($0))" } ?? "Until you're ready" }

    /// "Tue, Jan 5".
    static func day(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

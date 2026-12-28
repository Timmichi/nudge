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
    /// The one line on their row (board "Friends · Who needs you"), saying what to do next: "Call today, you promised",
    /// "Catch up, 1 day late", "Catch up today", "Catch up by Jan 5", "Back Mon, Jan 11". `promise` is what you promised
    /// them that's still open on Today. With no day to name, `statusLine`, as from a server that doesn't send how it
    /// stands yet.
    func rowLine(_ promise: TodayBoard.OpenPromise? = nil) -> String {
        guard let standing else { return statusLine }
        if let late = standing.late {
            // Catching up doesn't answer a promise you missed, so the line names what you promised.
            if let promise, promise.daysLate == standing.daysLate { return "\(promise.countsAs.title), \(late)" }
            // On a break only a missed promise makes you late. Until Today has loaded, the line can't say which.
            return standing.tag == .onBreak ? late : "Catch up, \(late)"
        }
        if let promise, promise.daysLate == 0 { return "\(promise.countsAs.title) today, you promised" }
        if standing.tag == .onBreak { return breakLine }
        if standing.tag == .due { return "Catch up today" }
        return standing.dueOn.map { "Catch up by \(LocalDay.words($0, .dateTime.month(.abbreviated).day()))" }
            ?? statusLine
    }

    /// The server's own line ("Caught up Dec 3"), with "No due day" for its "No rhythm".
    private var statusLine: String { status == "No rhythm" ? "No due day" : status }

    /// The line beside their tag on their page (spec "A friend's page"): "1 day late", "Due Tue, Jan 5", "Back Mon, Jan
    /// 11". nil when the tag says it all.
    var pageLine: String? {
        guard let standing else { return status }
        if let late = standing.late { return late }
        if standing.tag == .onBreak { return breakLine }
        if standing.tag == .due { return "Today" }
        return standing.dueOn.map { "Due \(Self.day($0))" }
    }

    /// When their break ends, also while they're waiting on you: "Back Mon, Jan 11".
    var breakLine: String { onBreak?.until.map { "Back \(Self.day($0))" } ?? "Until you're ready" }

    /// "Tue, Jan 5".
    static func day(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

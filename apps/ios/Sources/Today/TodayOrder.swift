import Foundation

/// One thing on Today, with what decides where it goes (spec F3, "Order on Today").
struct TodayItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Your promise for today.
        case promise
        /// Something a person sent you (v1.1), or a birthday: someone is waiting, or it's today only.
        case fromSomeone
        /// A rhythm nudge due today or overdue: leaving it costs a pip or the streak.
        case rhythmDue
        /// Nudge's other nudges.
        case otherNudge
        /// Costs nothing to leave (a hello, a plan step with no day).
        case noCost
    }

    let id: String
    let kind: Kind
    /// The time it's for, if it has one.
    var time: Date?
    /// When it arrived on Today.
    var waitingSince: Date

    /// Lower ranks come first.
    var rank: Int {
        switch kind {
        case .promise: 1
        case .fromSomeone: 2
        case .rhythmDue: 3
        case .otherNudge: 4
        case .noCost: 5
        }
    }
}

/// Spec F3 says the server sets this order; until F3 brings real bubbles, the phone orders the sample with the same
/// rule.
enum TodayOrder {
    /// Ranks by what it costs to leave each bubble, soonest first; within a rank, the earliest time, then whatever
    /// has waited longest. Things with a time come before things without one (spec F3 doesn't say; proposed). Last,
    /// the id, so the same data gives the same order on every load.
    static func areInOrder(_ a: TodayItem, _ b: TodayItem) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        switch (a.time, b.time) {
        case (let x?, let y?) where x != y: return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return a.waitingSince != b.waitingSince ? a.waitingSince < b.waitingSince : a.id < b.id
        }
    }

    static func sorted(_ items: [TodayItem]) -> [TodayItem] { items.sorted(by: areInOrder) }
}

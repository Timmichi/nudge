import SwiftUI

enum BubbleKind { case promise, rhythm, justInTime }

struct Bubble: Identifiable, Equatable {
    let id = UUID()
    var friend: String
    var title: String
    var label: String
    var stars: Int
    var kind: BubbleKind
    /// A promise for today, or a rhythm nudge due today: gets the time ring and the hourglass.
    var costsStrikeTonight: Bool = false
    /// Made at least a day ahead, so keeping it plays the second beat.
    var madeAhead: Bool = false

    static let samples: [Bubble] = [
        Bubble(friend: "sam", title: "Basketball with Sam", label: "PROMISE", stars: 40, kind: .promise, costsStrikeTonight: true, madeAhead: true),
        Bubble(friend: "noah", title: "Bring Noah some soup", label: "NUDGE · HE'S SICK", stars: 40, kind: .justInTime),
        Bubble(friend: "mom", title: "Send Mom the garden photos", label: "RHYTHM", stars: 5, kind: .rhythm, costsStrikeTonight: true),
        Bubble(friend: "priya", title: "Ask how the offer went", label: "NUDGE · OFFER DAY", stars: 5, kind: .justInTime),
        Bubble(friend: "leo", title: "Ask Leo about his new job", label: "RHYTHM · DUE FRI", stars: 20, kind: .rhythm),
        Bubble(friend: "priya", title: "Call Priya about the move", label: "RHYTHM · DUE SUN", stars: 20, kind: .rhythm),
        Bubble(friend: "noah", title: "Text Noah good luck", label: "PROMISE", stars: 5, kind: .promise, costsStrikeTonight: true),
        Bubble(friend: "leo", title: "Watch the game with Leo", label: "NUDGE · GAME NIGHT", stars: 20, kind: .justInTime),
        Bubble(friend: "mom", title: "Lunch with Mom", label: "RHYTHM · DUE MON", stars: 40, kind: .rhythm),
        Bubble(friend: "sam", title: "Help Sam move flats", label: "NUDGE · MOVING DAY", stars: 40, kind: .justInTime),
    ]
}

enum Drop: CaseIterable {
    case didIt, promise, dismiss, notToday, showUpNow, showedUp, callOff

    /// Where it lives around the friend: the body commits, the cloud at their feet is done,
    /// the left edge sets it aside.
    enum Role { case commit, done, aside }

    var role: Role {
        switch self {
        case .promise, .showUpNow: .commit
        case .didIt, .showedUp: .done
        case .dismiss, .notToday, .callOff: .aside
        }
    }

    var title: String {
        switch self {
        case .didIt: "Did it"
        case .promise: "Promise"
        case .dismiss: "Dismiss"
        case .notToday: "Not today"
        case .showUpNow: "Show up now"
        case .showedUp: "Already showed up"
        case .callOff: "Call it off"
        }
    }

    var icon: String {
        switch self {
        case .didIt, .showedUp: "checkmark"
        case .promise: "calendar.badge.checkmark"
        case .showUpNow: "paperplane.fill"
        case .dismiss, .callOff: "xmark"
        case .notToday: "moon.zzz"
        }
    }

    /// Calling off a promise on its day counts as broken, so the words say so.
    var letGo: String { self == .callOff ? "Let go: call it off · counts as broken" : "Let go: \(title.lowercased())" }

    /// Where the label sits, as a fraction of the holding area: beside the friend on the right (chest
    /// height, then leg height) so nothing covers their face (layout B, founder 2026-11-26), or tucked
    /// against the left edge at body height. The right-hand pills are drawn flush to the right margin;
    /// this point is their rough centre, used for catching the drop.
    var spot: UnitPoint {
        switch role {
        case .commit: UnitPoint(x: 0.8, y: 0.62)
        case .done: UnitPoint(x: 0.8, y: 0.84)
        case .aside: UnitPoint(x: 0.08, y: 0.45)
        }
    }

    /// A promise: Show up now, Already showed up, Call it off. A nudge: Promise, Did it, Dismiss
    /// (Not today for a rhythm nudge, and nothing to set aside on its due day).
    static func drops(for bubble: Bubble) -> [Drop] {
        switch bubble.kind {
        case .promise: [.showedUp, .showUpNow, .callOff]
        case .rhythm: bubble.costsStrikeTonight ? [.didIt, .promise] : [.didIt, .promise, .notToday]
        case .justInTime: [.didIt, .promise, .dismiss]
        }
    }
}

/// What the prototype knows about each friend: pips and how the relationship reads.
enum Friend {
    static let pips: [String: Int] = ["noah": 2, "sam": 4, "mom": 2, "priya": 3, "leo": 3]

    static func name(_ f: String) -> String { f.prefix(1).uppercased() + f.dropFirst() }

    static func status(_ f: String) -> String {
        switch pips[f] ?? 3 {
        case 5: "Close"
        case 4: "Warm"
        case 3: "Steady"
        case 2: "Needs care"
        default: "Drifting"
        }
    }

    static func pipColor(_ f: String) -> Color {
        switch pips[f] ?? 3 {
        case 4...: Color(red: 0.37, green: 0.6, blue: 0.45)
        case 3: Color(red: 0.91, green: 0.69, blue: 0.29)
        default: Color(red: 1, green: 0.48, blue: 0.35)
        }
    }

    /// Happy at 4–5, standing at 3, sad at 1–2 (only Noah has the happy and sad art in the prototype).
    static func avatar(_ f: String) -> String {
        if f == "noah" { return (pips[f] ?? 3) <= 2 ? "noah-sad" : "noah-happy" }
        return "stand-\(f)"
    }
}

enum Palette {
    static let maroon = Color(red: 0.70, green: 0.15, blue: 0.31)
    static let ink = Color(red: 0.11, green: 0.15, blue: 0.26)
    static let inkSoft = Color(red: 0.36, green: 0.39, blue: 0.47)
    static let label = Color(red: 0.18, green: 0.37, blue: 0.70)
    static let gold = Color(red: 0.83, green: 0.63, blue: 0.09)
    static let flame = Color(red: 0.91, green: 0.51, blue: 0.23)
}

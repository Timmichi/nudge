import CoreGraphics
import NudgeUI

/// What a held bubble can be dropped on (spec F6): pills around the friend, one meaning to each spot, as in the motion
/// prototype. High on the right is done, lower on the right a commitment, the left edge at head height sets it aside.
enum HoldAction: Equatable, CaseIterable {
    case didIt, showedUp, promise, showUpNow, skip, notToday, callOff

    /// Done, high on the right; a commitment (Promise on a nudge, Show up now on a promise), lower on the right; or set
    /// aside, on the left edge.
    enum Role { case done, commit, aside }

    var role: Role {
        switch self {
        case .didIt, .showedUp: .done
        case .promise, .showUpNow: .commit
        case .skip, .notToday, .callOff: .aside
        }
    }

    /// Dropped here, the bubble goes (done or set aside); Promise, Show up now and Call it off send it home first, and
    /// open their sheet.
    var leavesTheBoard: Bool { ![.promise, .showUpNow, .callOff].contains(self) }

    var title: String {
        switch self {
        case .didIt: "Did it"
        case .showedUp: "Already showed up"
        case .promise: "Promise"
        case .showUpNow: "Show up now"
        case .skip: "Skip"
        case .notToday: "Not today"
        case .callOff: "Call it off"
        }
    }

    var systemImage: String {
        switch self {
        case .didIt, .showedUp: "checkmark"
        case .promise: "calendar.badge.plus"
        case .showUpNow: "paperplane"
        case .skip: "forward.end"
        case .notToday: "moon.zzz"
        case .callOff: "xmark"
        }
    }

    /// The top while over it. A bubble on Today is on its day, so calling it off counts as broken, and the words say
    /// so; on a later day it's before its day, so they don't. They never say "free" or "cost" (decision log
    /// 2026-11-27). Done before its day while the bonus is on offer, they say it ends (Tim, 2026-12-16).
    func letGo(laterDay: Bool = false, endsBonus: Bool = false) -> String {
        switch self {
        case .showedUp where laterDay && endsBonus: "Let go: already showed up · ends the Kept your word bonus"
        case .callOff: laterDay ? "Let go: call it off" : "Let go: call it off · counts as broken"
        case .skip: "Let go: skip · won't count against you"
        default: "Let go: \(title.lowercased())"
        }
    }

    /// The top's colour while over it (spec F6, decided 2026-12-13): magenta for doing something for the friend (Did
    /// it, Promise, Show up now), dark for setting aside.
    var letGoStyle: Toast.Style { role == .aside ? .ink : .maroon }

    /// Where it's caught, as a share of the hold stage (`HoldLayout`): a right thumb holding the bubble covers the
    /// lower right, so done sits high on the right, beside the friend's head, a commitment below it, and setting aside
    /// on the left edge at head height. The motion prototype's spots.
    var spot: CGPoint {
        switch role {
        case .done: CGPoint(x: 0.8, y: 0.22)
        case .commit: CGPoint(x: 0.8, y: 0.42)
        case .aside: CGPoint(x: 0.08, y: 0.42)
        }
    }

    /// The pills for a bubble: a nudge Did it, Promise and Skip (Not today for a rhythm nudge); a promise Already showed
    /// up, Show up now and Call it off. A promise to yourself has no Show up now: there's no one to show up for (spec
    /// F6). On a later day a promise has only Already showed up and Call it off (Show up now is about today), and a
    /// nudge none: it's only to look at (Tim, 2026-12-15).
    static func actions(for bubble: Bubble, laterDay: Bool = false) -> [HoldAction] {
        guard laterDay else { return actions(for: bubble.kind, forYourself: bubble.people.isEmpty) }
        return bubble.kind == .promise ? [.showedUp, .callOff] : []
    }

    static func actions(for kind: Bubble.Kind, forYourself: Bool = false) -> [HoldAction] {
        switch kind {
        case .promise: forYourself ? [.showedUp, .callOff] : [.showedUp, .showUpNow, .callOff]
        case .rhythm: [.didIt, .promise, .notToday]
        case .justInTime, .birthday, .birthdayToday: [.didIt, .promise, .skip]
        }
    }

    /// The action the finger is over, if any: only inside an action's pill, give or take `NudgeMotion.Hold.dropSlop`,
    /// never merely near one (Tim, 2026-12-14: "Let go: promise" showed with the bubble well left of the Promise pill,
    /// because any point within 112 pt of its spot counted). `pills` are the pills' frames on the hold stage, as drawn.
    /// Outside every pill nothing is live, so letting go sends the bubble home.
    static func over(_ point: CGPoint, pills: [HoldAction: CGRect]) -> HoldAction? {
        let slop = NudgeMotion.Hold.dropSlop
        return pills.filter { $0.value.insetBy(dx: -slop, dy: -slop).contains(point) }
            .min {
                hypot($0.value.midX - point.x, $0.value.midY - point.y)
                    < hypot($1.value.midX - point.x, $1.value.midY - point.y)
            }?
            .key
    }
}

/// When an action goes live (spec F6). Once the bubble has been clear of every action, an action is live as soon as
/// it's over one. If it lifted already on one, nothing happens until it has stayed there `NudgeMotion.armAction`,
/// silently; then that action is live as normal.
struct HoldArming {
    /// Clear of every action since the lift, or waited long enough on one.
    private(set) var armed = false
    /// The action it lifted on, waiting out its 0.3 s.
    private(set) var waitingOn: HoldAction?

    /// The finger is over `action` (nil for none). Answers the live action, and whether a wait on a new action starts.
    mutating func move(over action: HoldAction?) -> (live: HoldAction?, startWait: Bool) {
        if armed { return (action, false) }
        guard let action else {
            armed = true
            waitingOn = nil
            return (nil, false)
        }
        guard waitingOn != action else { return (nil, false) }
        waitingOn = action
        return (nil, true)
    }

    /// The wait on `action` is over: if it's still there, it's live. Answers whether it is.
    mutating func waited(on action: HoldAction) -> Bool {
        guard !armed, waitingOn == action else { return false }
        armed = true
        waitingOn = nil
        return true
    }
}

import SwiftUI

/// Every bubble is a nudge or a promise. Nudges come only from Nudge: a rhythm nudge or a just-in-time nudge.
/// What you make yourself is a promise, or a reminder when nothing is at stake (founder, 2026-11-27).
enum BubbleKind { case promise, rhythm, justInTime }

struct Bubble: Identifiable, Equatable {
    var id = UUID()
    /// The art to show (head-…, stand-…). The founder's real friends borrow existing art for now.
    var friend: String
    /// The name to show.
    var who: String
    var title: String
    /// The stored label for a promise ("PROMISE · SAT 6 PM"); nudges build theirs (see `label(evening:)`).
    var label: String
    var stars: Int
    var kind: BubbleKind
    /// Which day of the week strip it's on: 0 is today (Friday, Nov 27), 1 tomorrow, and so on.
    var day: Int = 0
    /// A promise: due on its day.
    var due: Bool = false
    /// A rhythm nudge: the day its rhythm is due. On that day it gets the ring and Not today goes away.
    var rhythmDue: Int? = nil
    /// One date of a daily or regular promise (Call Rachel every day): before its day it can be skipped for free.
    var regular: Bool = false
    /// Made at least a day ahead, so keeping it plays the second beat.
    var madeAhead: Bool = false
    /// A rhythm nudge: what doing it counts as (Text, Call…), which sets its stars.
    var counts: CatchUpKind? = nil

    /// Must be done on its day: a promise, or a rhythm nudge on its due day.
    var isDue: Bool { kind == .promise ? due : kind == .rhythm && day >= (rhythmDue ?? 99) }
    /// Due and on today: gets the time ring and the hourglass, and costs a strike tonight if left.
    var costsStrikeTonight: Bool { isDue && day == 0 }

    /// What the bubble's label says. Due today adds the time left; a just-in-time nudge says it leaves tonight.
    func label(evening: Bool, rings: Bool = false) -> String {
        switch kind {
        case .promise:
            guard costsStrikeTonight, rings else { return label }
            return evening ? "\(label) · 3 H LEFT" : "\(label) · TODAY"
        case .rhythm:
            guard let due = rhythmDue else { return "RHYTHM" }
            if day < due { return "RHYTHM · DUE \(Week.abbr[due])" }
            if day == 0 { return evening && rings ? "RHYTHM · 3 H LEFT" : "RHYTHM · DUE TODAY" }
            return "RHYTHM · DUE"
        case .justInTime: return day > 0 ? "NUDGE · \(Week.abbr[day])" : evening ? "UNTIL TONIGHT" : "TODAY ONLY"
        }
    }

    /// The stamp on the bubble's rim repeats what it is as an icon (board "your real week v2"): a promise is
    /// maroon with a handshake, a rhythm nudge blue with the repeat arrows, a just-in-time nudge blue with a
    /// calendar clock. `asset` is an image in the catalog; otherwise it's an SF Symbol.
    var stamp: (icon: String, asset: Bool, color: Color) {
        switch kind {
        case .promise: ("stamp-handshake", true, Palette.maroon)
        case .rhythm: ("repeat", false, Palette.nudgeBlue)
        case .justInTime: ("calendar.badge.clock", false, Palette.nudgeBlue)
        }
    }

    /// The founder's real week (2026-11-27): calling Rachel every day, dinner for his parents on Saturday,
    /// basketball with Mathias on Monday. Rachel uses Priya's art, Mathias Sam's, his parents Mom's.
    /// Friday also has one of each kind of nudge so every set of actions can be tried: Noah and Leo are
    /// the prototype's example friends.
    static var week: [Bubble] {
        var all: [Bubble] = (0..<8).map { d in
            Bubble(friend: "priya", who: "Rachel", title: "Call Rachel", label: "DAILY PROMISE",
                   stars: 20, kind: .promise, day: d, due: true, regular: true)
        }
        all.append(Bubble(friend: "mom", who: "Mom & Dad", title: "Dinner for Mom & Dad", label: "PROMISE · SAT 6 PM",
                          stars: 40, kind: .promise, day: 1, due: true, madeAhead: true))
        all.append(Bubble(friend: "sam", who: "Mathias", title: "Basketball with Mathias", label: "PROMISE · MON",
                          stars: 20, kind: .promise, day: 3, due: true, madeAhead: true))
        all.append(Bubble(friend: "noah", who: "Noah", title: "Call Noah to catch up", label: "",
                          stars: 20, kind: .rhythm, day: 0, rhythmDue: 1, counts: .call))
        all.append(Bubble(friend: "leo", who: "Leo", title: "Text Leo good luck on his first day", label: "",
                          stars: 5, kind: .justInTime, day: 0))
        return all + busy(day: 2)
    }

    /// Five more for one day, so a day has more than five bubbles and they scroll (examples, like Noah and Leo).
    /// Leo has two bubbles that day, to show two for one friend.
    static func busy(day: Int) -> [Bubble] {
        let d = Week.abbr[day]
        return [
            Bubble(friend: "leo", who: "Leo", title: "Text Leo happy birthday", label: "", stars: 5, kind: .justInTime, day: day),
            Bubble(friend: "sam", who: "Mathias", title: "Help Mathias move his couch", label: "PROMISE · \(d) 2 PM",
                   stars: 40, kind: .promise, day: day, due: true, madeAhead: true),
            Bubble(friend: "noah", who: "Noah", title: "Pray for Noah's interview", label: "PROMISE · \(d)",
                   stars: 10, kind: .promise, day: day, due: true, madeAhead: true),
            Bubble(friend: "mom", who: "Mom & Dad", title: "Send Mom & Dad the dinner photos", label: "", stars: 5, kind: .justInTime, day: day),
            Bubble(friend: "leo", who: "Leo", title: "Give Leo his book back", label: "PROMISE · \(d)",
                   stars: 20, kind: .promise, day: day, due: true, madeAhead: true),
        ]
    }
}

/// Something to remember, for a plan or just for you. Lives in the reminders tray, never a bubble, and
/// never counts toward clearing the day or the streak (founder, 2026-11-27).
struct Reminder: Identifiable, Equatable {
    var id = UUID()
    var day: Int
    var title: String
    var note: String = ""
    /// Minutes after midnight, or nil for any time that day.
    var minutes: Int? = nil
    var icon: String = "bell"
    /// The plan it belongs to ("Dinner for Mom & Dad"), or nil when it's just for you.
    var plan: String? = nil
    var repeats: String? = nil
    var done = false
    /// When it was added, so reminders without a time keep the order you added them in.
    var added = Date()

    var time: String {
        guard let m = minutes else { return "Any time" }
        let h = m / 60, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return mm == 0 ? "\(h12) \(h < 12 ? "AM" : "PM")" : "\(h12):\(String(format: "%02d", mm)) \(h < 12 ? "AM" : "PM")"
    }

    var subtitle: String {
        let whose = plan ?? "Just me"
        return [whose, repeats, note.isEmpty ? nil : note].compactMap { $0 }.joined(separator: " · ")
    }

    /// Timed ones first, in time order (the order they'll notify you); then the ones for any time, in the
    /// order you added them.
    static func sorted(_ list: [Reminder]) -> [Reminder] {
        list.sorted { a, b in
            switch (a.minutes, b.minutes) {
            case let (x?, y?): x != y ? x < y : a.added < b.added
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): a.added < b.added
            }
        }
    }

    static var week: [Reminder] {
        let t0 = Date(timeIntervalSince1970: 0)
        return [
            Reminder(day: 0, title: "Buy ingredients", note: "Pasta, garlic, parmesan", icon: "cart",
                     plan: "Dinner for Mom & Dad", added: t0),
            Reminder(day: 0, title: "Ask Mathias which court", icon: "basketball",
                     plan: "Basketball with Mathias", added: t0.addingTimeInterval(2)),
            Reminder(day: 0, title: "Chest day at the gym", minutes: 18 * 60, icon: "dumbbell", repeats: "Every Friday",
                     added: t0.addingTimeInterval(1)),
            Reminder(day: 1, title: "Start cooking", minutes: 16 * 60, icon: "frying.pan", plan: "Dinner for Mom & Dad", added: t0),
            Reminder(day: 1, title: "Children's ministry tomorrow", note: "Bring the craft box", minutes: 19 * 60,
                     icon: "building.columns", added: t0),
            Reminder(day: 2, title: "Children's ministry", minutes: 9 * 60, icon: "building.columns", repeats: "Every Sunday", added: t0),
            Reminder(day: 7, title: "Chest day at the gym", minutes: 18 * 60, icon: "dumbbell", repeats: "Every Friday", added: t0),
        ]
    }
}

/// The days in the strip: Friday Nov 27 (today) to the next Friday, which peeks in at the edge.
enum Week {
    private static let allShort3 = ["Fri", "Sat", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let allDates = [27, 28, 29, 30, 1, 2, 3, 4, 5, 6]
    private static let allNames = ["Friday", "Saturday", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    private static let allMonths = ["NOV", "NOV", "NOV", "NOV", "DEC", "DEC", "DEC", "DEC", "DEC", "DEC"]

    /// Which real day is today: 0 is Friday, Nov 27. The "next morning" scenario moves it on a day.
    static var start = 0

    private static func eight<T>(_ all: [T]) -> [T] { Array(all[start..<start + 8]) }
    /// The same short names everywhere: the strip, the title, the toasts.
    static var short3: [String] { eight(allShort3) }
    static var abbr: [String] { short3.map { $0.uppercased() } }
    static var letters: [String] { short3.map { String($0.prefix(1)) } }
    static var dates: [Int] { eight(allDates) }
    static var names: [String] { eight(allNames) }
    static var short: [String] { (0..<8).map { "\(abbr[$0]), \(allMonths[start + $0]) \(dates[$0])" } }
}

enum Drop: CaseIterable {
    case didIt, promise, dismiss, notToday, showUpNow, showedUp, callOff, callOffFree, skip

    /// Where it lives around the friend: the body commits, the cloud at their feet is done,
    /// the left edge sets it aside.
    enum Role { case commit, done, aside }

    var role: Role {
        switch self {
        case .promise, .showUpNow: .commit
        case .didIt, .showedUp: .done
        case .dismiss, .notToday, .callOff, .callOffFree, .skip: .aside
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
        case .callOffFree: "Call it off"
        case .skip: "Skip this day"
        }
    }

    var icon: String {
        switch self {
        case .didIt, .showedUp: "checkmark"
        case .promise: "calendar.badge.checkmark"
        case .showUpNow: "paperplane.fill"
        case .dismiss, .callOff, .callOffFree: "xmark"
        case .notToday: "moon.zzz"
        case .skip: "forward.end"
        }
    }

    /// Calling off a promise on its day counts as broken, so the words say so.
    /// The words never say "free" or "cost" (founder, 2026-11-27): they say whether it counts against you.
    var letGoText: String {
        switch self {
        case .callOff: "Let go: call it off · counts as broken"
        case .callOffFree, .skip: "Let go: \(title.lowercased()) · won't count against you"
        default: "Let go: \(title.lowercased())"
        }
    }

    /// Where the label sits, as a fraction of the holding area. A right thumb holding the bubble covers
    /// the right side from the bottom up to the top of the friend's head, so nothing sits there: Promise
    /// is on the right level with the head, and Did it higher still, above the head (founder, 2026-11-27).
    /// Set-aside is tucked against the left edge at head height. The right-hand pills are drawn flush to
    /// the right margin; this point is their rough centre, used for catching the drop.
    var spot: UnitPoint {
        switch role {
        case .done: UnitPoint(x: 0.8, y: 0.22)
        case .commit: UnitPoint(x: 0.8, y: 0.42)
        case .aside: UnitPoint(x: 0.08, y: 0.42)
        }
    }

    /// The drag pills (F6). A promise on its day: Already showed up, Show up now, Call it off (counts as
    /// broken). Before its day: Show up now (do it early) and, on the left, Skip this day (one date of a
    /// daily promise) or Call it off (a one-off), both free. A rhythm nudge: Did it, Promise, Not today
    /// (gone on its due day). A just-in-time nudge: Did it, Promise, Dismiss.
    static func drops(for bubble: Bubble) -> [Drop] {
        switch bubble.kind {
        case .promise:
            bubble.day == 0 ? [.showedUp, .showUpNow, .callOff] : [.showUpNow, bubble.regular ? .skip : .callOffFree]
        case .rhythm: bubble.isDue ? [.didIt, .promise] : [.didIt, .promise, .notToday]
        case .justInTime: [.didIt, .promise, .dismiss]
        }
    }

    /// The tap menu adds to the pills: a nudge gets Show up now first.
    static func menu(for bubble: Bubble) -> [Drop] {
        bubble.kind == .promise ? drops(for: bubble) : [.showUpNow] + drops(for: bubble)
    }
}

/// What the prototype knows about each friend: pips and how the relationship reads.
enum Friend {
    static let startPips: [String: Int] = ["noah": 2, "sam": 4, "mom": 2, "priya": 3, "leo": 3]
    /// Changes in the prototype when a promise is called off on its day; reset puts it back.
    static var pips = startPips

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
    /// The nudge stamp's blue (#3D6FC4 on the board) and the stamp's cream rim and icon (#FFFBF4).
    static let nudgeBlue = Color(red: 0.24, green: 0.44, blue: 0.77)
    static let cream = Color(red: 1, green: 0.98, blue: 0.96)
    /// The Today backdrop's soft blue (#EEF3FB), one of the sheet looks to try.
    static let softBlue = Color(red: 0.933, green: 0.953, blue: 0.984)
}

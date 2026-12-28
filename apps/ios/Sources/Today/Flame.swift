import NudgeUI

/// The flame as GET /v1/today sends it (specs/008-stars-streak, "The flame"): how it's doing, who is late, and what it
/// went up to since the app last showed it.
struct Flame: Equatable, Sendable {
    struct Late: Equatable, Sendable {
        let friendId: String
        let daysLate: Int
    }

    /// It went up since the app last showed it: from 22 to 23, with the highest colour day it passed, if any.
    struct WentUp: Equatable, Sendable {
        let from: Int
        let to: Int
        let milestone: Int?
    }

    /// This month's save (specs/008-stars-streak, "Screens").
    struct Save: Equatable, Sendable {
        /// Today is the day to use it.
        let open: Bool
        let savedToday: Bool
        var nextOn: String? = nil
    }

    let state: FlameState
    /// Longest first.
    var late: [Late] = []
    var wentUp: WentUp? = nil
    /// The day it went out ("2026-12-22"); nil while it burns, and from a server that doesn't send it.
    var outOn: String? = nil
    /// How far the flame that went out had got; nil from a server that doesn't send it.
    var gotTo: Int? = nil
    var save: Save? = nil
    /// Paused because no friend has a rhythm.
    var noRhythms = false

    /// The day it went out, for under "Out" ("Tue, Dec 22").
    var outSince: String? {
        state == .out
            ? outOn.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) } : nil
    }

    /// It pauses for 2 late days and goes out on the third.
    static let pausedDays = 2

    /// How many days it has been paused: as long as the friend who has waited longest is late. 0 when
    /// nobody is: a day no friend has a rhythm pauses it too.
    var daysLate: Int { late.first?.daysLate ?? 0 }

    /// Late the longest: catching up with them is what keeps the flame, or brings it back soonest.
    var longest: [Late] { late.filter { $0.daysLate == late.first?.daysLate } }

    /// "Leo", "Leo and Mia", "Leo, Mia and Sam", as said in a sentence.
    private static func joined(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The friends late the longest, by what saves the flame: any catch-up, or keeping a promise that's still open
    /// (a missed promise makes you late until it's answered, whatever else you do). `promised` holds those friends' ids.
    private func toSave(_ promised: Set<String>, name: (String) -> String?) -> (catchUp: [String], keep: [String]) {
        func names(_ late: [Late]) -> [String] { late.compactMap { name($0.friendId) }.map(plainName) }
        return (
            names(longest.filter { !promised.contains($0.friendId) }),
            names(longest.filter { promised.contains($0.friendId) })
        )
    }

    /// On the last day before the flame goes out, what saves it ("A call or a text to Leo is enough."); nil on any
    /// other day. `name` gives a friend's name.
    func lastDayWords(promised: Set<String> = [], name: (String) -> String?) -> String? {
        guard state == .paused, late.first?.daysLate == Self.pausedDays else { return nil }
        let (catchUp, keep) = toSave(promised, name: name)
        let promise = "your promise to \(Self.joined(keep))"
        switch (catchUp.count, keep.count) {
        case (0, 0): return nil
        case (1, 0): return "A call or a text to \(catchUp[0]) is enough."
        case (_, 0): return "A call or a text each to \(Self.joined(catchUp)) is enough."
        case (0, _): return "Keep \(promise) today."
        default: return "Call or text \(Self.joined(catchUp)), and keep \(promise)."
        }
    }

    /// The flame page's card: who is late, over the rule and the day to catch up by while the flame can still be kept.
    /// Paused with nobody late, it says why.
    func card(today: String, promised: Set<String> = [], name: (String) -> String?) -> (title: String, words: String) {
        let rule =
            "Your flame grows every day nobody is late. It pauses for \(Self.pausedDays) late days and goes out on the "
            + "third."
        if state == .paused, late.isEmpty {
            if save?.savedToday == true {
                return ("You saved your flame", "It grows again tomorrow if nobody is late.")
            }
            if noRhythms {
                return (
                    "Your flame is paused",
                    "None of your friends has a rhythm. Set one and your flame can grow again."
                )
            }
        }
        let names = late.compactMap { name($0.friendId) }.map(plainName)
        guard let days = late.first?.daysLate, !names.isEmpty else { return ("How your flame grows", rule) }
        let title =
            names.count == 1
            ? "\(names[0]) is \(StreakRead.days(days)) late" : "\(Self.joined(names)) are late"
        guard state == .paused else { return (title, rule) }
        let by = LocalDay.words(
            // On the third day, with a save left, it's today.
            LocalDay.adding(max(0, Self.pausedDays - days), to: today),
            .dateTime.weekday(.abbreviated).month(.abbreviated).day()
        )
        // With several late, only the ones late the longest have to be caught up with by then.
        let (catchUp, keep) = toSave(promised, name: name)
        let who = names.count == 1 ? "" : " with \(Self.joined(catchUp))"
        let promise = "your promise to \(Self.joined(keep))"
        let what =
            keep.isEmpty
            ? "Catch up\(who)" : catchUp.isEmpty ? "Keep \(promise)" : "Catch up\(who) and keep \(promise)"
        return (title, "\(rule) \(what) by \(by) to \(keep.isEmpty ? "keep" : "save") it.")
    }
}

/// The flame page's card once it's out (specs/008-stars-streak, "Screens"): when, how far it got and why, and what
/// starts a new one.
struct FlameOut: Equatable {
    /// What the button does: one late friend opens what's waiting for them, several go back to Today.
    enum Next: Equatable {
        case friend(String)
        case today
    }

    let title: String
    let words: String
    /// Nothing to tap when nobody is late.
    let button: (title: String, next: Next)?

    static func == (a: FlameOut, b: FlameOut) -> Bool {
        a.title == b.title && a.words == b.words && a.button?.title == b.button?.title
            && a.button?.next == b.button?.next
    }
}

extension Flame {
    /// nil while it burns, and when the server doesn't say which day it went out. `noRhythms`: no friend has a rhythm,
    /// so no day can start a new one.
    func out(
        today: String, promised: Set<String> = [], noRhythms: Bool = false, name: (String) -> String?
    ) -> FlameOut? {
        guard state == .out, let outOn, let outSince else { return nil }
        let everyone = self.late
        let late = everyone.compactMap { late in
            name(late.friendId).map { (id: late.friendId, days: late.daysLate, name: plainName($0)) }
        }
        // Only a friend who was already 3 days late that day put it out: one who came due since didn't, and neither did
        // anyone if you let a promise go.
        let daysOut = LocalDay.days(from: outOn, to: today)
        let because = late.filter { $0.days - daysOut > Self.pausedDays }.map(\.name)
        let why =
            because.isEmpty
            ? nil
            : "\(Self.joined(because)) \(because.count == 1 ? "was" : "were") \(Self.pausedDays + 1) days late"
        let past = [gotTo.map { "It got to \(StreakRead.days($0))" }, why].compactMap(\.self)
        // A new one starts on a day nobody is late, so everyone who is late now has to be caught up with.
        let catchUp = late.filter { !promised.contains($0.id) }.map(\.name)
        let keep = late.filter { promised.contains($0.id) }.map(\.name)
        let promise = "your promise to \(Self.joined(keep))"
        let next: String
        if everyone.isEmpty {
            next =
                noRhythms
                ? "None of your friends has a rhythm. Set one and a new flame can start."
                : "A new one starts at 1 on the next day nobody is late."
        } else if late.count < everyone.count {
            // Someone's name hasn't loaded: never leave them out, as if they weren't late.
            next = "Catch up with everyone who’s late and a new one starts at 1."
        } else {
            next =
                (keep.isEmpty
                    ? "Catch up with \(Self.joined(catchUp))"
                    : catchUp.isEmpty
                        ? "Keep \(promise)" : "Catch up with \(Self.joined(catchUp)), keep \(promise),")
                + " and a new one starts at 1."
        }
        let button: (String, FlameOut.Next)? =
            everyone.count > 1 || late.count < everyone.count
            ? ("See who’s late", .today)
            : late.first.map { (keep.isEmpty ? "Catch up with \($0.name)" : "Keep \(promise)", .friend($0.id)) }
        return FlameOut(
            title: "It went out on \(outSince)",
            words: (past.isEmpty ? "" : past.joined(separator: ", then ") + ". ") + next, button: button)
    }
}

extension TodayStore {
    /// The flame screen's button: what makes the friend late, else their bubble, or their page with nothing on today.
    /// Not over what opened meanwhile (the check-in, say).
    func catchUp(with friendId: String) {
        guard sheet == nil, !covered, let board else { return }
        sheet = board.sheet(forLate: friendId) ?? board.lateBubble(for: friendId).flatMap { board.sheet(for: $0.id) }
        if sheet == nil { friendPage = friendId }
    }

    /// The flame page's button once it's out.
    func startANewFlame(_ next: FlameOut.Next) {
        switch next {
        case .friend(let id):
            sheet = board?.sheet(forLate: id)
            // What makes them late has left Today: a catch-up goes in on their page.
            if sheet == nil { friendPage = id }
        case .today:
            sheet = nil
            // The late bubbles are today's, and the flame can be tapped from any day.
            goToDay = 0
        }
    }
}

extension TodayBoard {
    /// A friend's name from today's bubbles, for when the friends list hasn't loaded.
    func name(ofFriend id: String) -> String? {
        days.first?.open.lazy.flatMap(\.friends).first { $0.id == id }?.shortName
    }

    /// What a tap on an open bubble opens: a promise's card, any day's; a nudge's details sheet, only today's, since
    /// answering happens on its day.
    func sheet(for id: String) -> TodaySheet? {
        guard let item = days.lazy.flatMap(\.open).first(where: { $0.id == id }) else { return nil }
        if let promise = item.promise { return .card(.edit(promise)) }
        return item.nudge != nil && days.first?.open.contains { $0.id == id } == true ? .nudge(id) : nil
    }

    /// What makes this friend late, open on Today: a missed promise before a nudge, as keeping it is a catch-up too and
    /// a catch-up doesn't keep it; then the one waiting longest.
    func sheet(forLate friendId: String) -> TodaySheet? {
        let waiting = (days.first?.open ?? []).filter { item in
            item.daysLate != nil && item.friends.contains { $0.id == friendId }
        }
        let first = waiting.max { a, b in
            (a.promise == nil ? 0 : 1, a.daysLate ?? 0) < (b.promise == nil ? 0 : 1, b.daysLate ?? 0)
        }
        return first.flatMap { sheet(for: $0.id) }
    }

    /// The late friends whose own missed promise is still open: only answering it ends that late day. While the flame
    /// burns, one that's less late than the friend isn't what puts it out next, so it isn't here. Once it's out every
    /// one is, as a new flame waits for them all.
    var latePromises: Set<String> {
        let late = Dictionary((flame?.late ?? []).map { ($0.friendId, $0.daysLate) }, uniquingKeysWith: max)
        let open = (days.first?.open ?? []).compactMap { item in item.daysLate.map { (item, $0) } }
        return Set(
            open.flatMap { item, days in
                (item.promise?.openFriends ?? []).map(\.id).filter { id in
                    flame?.state == .out ? late[id] != nil : late[id] == days
                }
            })
    }
}

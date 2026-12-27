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
    /// The day it went out, and the number it had got to.
    var outOn: String? = nil
    var gotTo: Int? = nil
    var save: Save? = nil
    /// Paused because no friend has a rhythm.
    var noRhythms = false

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

extension TodayBoard {
    /// The late friends whose own missed promise is still open: only answering it ends that late day. One that's less
    /// late than the friend isn't what puts the flame out next, so it isn't here.
    var latePromises: Set<String> {
        let late = Dictionary((flame?.late ?? []).map { ($0.friendId, $0.daysLate) }, uniquingKeysWith: max)
        let open = (days.first?.open ?? []).compactMap { item in item.daysLate.map { (item, $0) } }
        return Set(
            open.flatMap { item, days in
                (item.promise?.openFriends ?? []).map(\.id).filter { late[$0] == days }
            })
    }
}

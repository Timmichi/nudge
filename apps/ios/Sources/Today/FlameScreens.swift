import Foundation
import NudgeUI
import Observation
import SwiftUI

/// The flame's own full screens on Today (specs/008-stars-streak, "Screens"): which one is due, and the days each has
/// already shown. Kept on this phone, apart for each account, so none shows twice.
@MainActor @Observable final class FlameScreens {
    struct Screen: Equatable {
        let kind: FlameScreen.Kind
        let line: String
        var button = ""
        /// Whose bubble the button opens.
        var friendId: String? = nil
        /// The day it's for: it shows once for that day.
        let day: String
    }

    /// The last day each one showed.
    private struct Seen: Codable {
        var goingOut: String?
        var saved: String?
        var out: String?
    }

    private(set) var showing: Screen?
    private var seen: Seen { didSet { defaults.set(try? JSONEncoder().encode(seen), forKey: key) } }
    private let key: String
    private let defaults: UserDefaults

    init(account: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "flame-screens-\(account)"
        seen = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Seen.self, from: $0) } ?? Seen()
    }

    /// The screen today's board asks for and this phone hasn't shown; nil too while a name it needs isn't here yet.
    func due(_ board: TodayBoard?, name: (String) -> String?) -> Screen? {
        guard let board, let flame = board.flame, let today = board.days.first?.date else { return nil }
        switch flame.state {
        case .going: return nil
        case .out:
            guard let outOn = flame.outOn, outOn != seen.out, let ask = board.ask(of: flame.late, name: name) else {
                return nil
            }
            let gotTo = flame.gotTo.map { "It got to \($0 == 1 ? "1 day" : "\($0.formatted()) days"). " } ?? ""
            // "…and do what you promised Mom" has its own "and".
            let and = ask.words.contains(" and ") ? ", and" : " and"
            return Screen(
                kind: .out, line: "\(gotTo)\(ask.words)\(and) a new one starts at 1.", button: ask.button,
                friendId: ask.friendId, day: outOn)
        case .paused:
            guard let save = flame.save else { return nil }
            if save.savedToday {
                guard let next = save.nextOn, seen.saved != today else { return nil }
                let day = LocalDay.words(next, .dateTime.month(.abbreviated).day())
                return Screen(kind: .saved(days: board.streak), line: "Your next save is on \(day).", day: today)
            }
            guard save.open, seen.goingOut != today, let ask = board.ask(of: flame.longest, name: name) else {
                return nil
            }
            return Screen(
                kind: .goingOut(days: board.streak),
                line: "\(ask.words) today and it stays at \(board.streak.formatted()).", button: ask.button,
                friendId: ask.friendId, day: today)
        }
    }

    /// It opens at once, with no slide up over Today, and counts as shown from here on.
    func show(_ screen: Screen) {
        switch screen.kind {
        case .goingOut: seen.goingOut = screen.day
        case .out: seen.out = screen.day
        case .saved:
            seen.saved = screen.day
            // Undone, the flame is going out again: you know.
            seen.goingOut = screen.day
        }
        FlameMoment.still { showing = screen }
    }

    func close() { FlameMoment.still { showing = nil } }

    /// The account is gone.
    func forget() { defaults.removeObject(forKey: key) }
}

extension TodayBoard {
    /// What `late` friends need, worded as the notifications are (rules/notifications.ts, `whatToDo`): "Catch up with Leo
    /// and do what you promised Mom". The button asks for the first of them. Nil while someone's name isn't known.
    fileprivate func ask(of late: [Flame.Late], name: (String) -> String?) -> (
        words: String, button: String, friendId: String
    )? {
        let onToday = Dictionary(
            (days.first?.open ?? []).flatMap(\.friends).map { ($0.id, $0.shortName) },
            uniquingKeysWith: { first, _ in first })
        let names = late.compactMap { late in
            (onToday[late.friendId] ?? name(late.friendId)).map { (id: late.friendId, name: plainName($0)) }
        }
        guard !names.isEmpty, names.count == late.count else { return nil }
        let promised = latePromises
        let catchUp = names.filter { !promised.contains($0.id) }
        let keep = names.filter { promised.contains($0.id) }
        func words(_ who: [(id: String, name: String)], _ verb: String) -> String? {
            guard let last = who.last?.name else { return nil }
            let others = who.dropLast().map(\.name).joined(separator: ", ")
            return "\(verb) \(others.isEmpty ? last : "\(others) & \(last)")"
        }
        let (caught, kept) = ("Catch up with", "Do what you promised")
        let first = catchUp.first ?? keep[0]
        let both = [words(catchUp, caught), words(keep, catchUp.isEmpty ? kept : "do what you promised")]
        return (
            both.compactMap(\.self).joined(separator: " and "),
            "\(catchUp.isEmpty ? kept : caught) \(first.name)", first.id
        )
    }

    /// The bubble that ends a friend's late day: their latest one, else any of theirs on today.
    func lateBubble(for friendId: String) -> Item? {
        let theirs = (days.first?.open ?? []).filter { $0.friends.contains { $0.id == friendId } }
        return theirs.filter { $0.daysLate != nil }.max { $0.daysLate ?? 0 < $1.daysLate ?? 0 } ?? theirs.first
    }
}

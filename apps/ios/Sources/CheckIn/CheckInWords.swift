import Foundation
import NudgeUI

// The check-in's words (specs/008-stars-streak, "The check-in").
extension CheckInQuestion {
    /// "Mom", "Leo and Mia".
    private var who: String { Self.joined(friends.map { plainName($0.name) }) }

    static func joined(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The server's words name one friend; a promise with several names them all.
    private func naming(_ words: String) -> String {
        let names = friends.map { plainName($0.name) }
        guard names.count > 1, !names.dropFirst().contains(where: words.contains),
            let first = words.range(of: names[0])
        else { return words }
        return words.replacingCharacters(in: first, with: who)
    }

    /// "Did you call Mom yesterday?", "Did hotpot with Ingrid happen on Monday?", "Did you catch up with Leo
    /// yesterday?"; several missed dates of a repeating promise are named under it instead.
    func words(today: String) -> String {
        let day = rows[0].day
        let when =
            !dates.isEmpty
            ? ""
            : day == LocalDay.adding(-1, to: today)
                ? " yesterday" : " on \(LocalDay.words(day, .dateTime.weekday(.wide)))"
        guard kind == .promise else { return "Did you catch up with \(who)\(when)?" }
        return switch rows[0].promised {
        case .did(let words): "Did you \(naming(words))\(when)?"
        case .happened(let words): "Did \(naming(words)) happen\(when)?"
        }
    }

    /// Why it's asked, or what a Yes still needs.
    func detail(_ pick: CheckInPick?) -> String {
        if let pick, !pick.isReady(for: self) { return kind == .dueDay ? "What did you do?" : "Tap the days you did." }
        guard kind == .promise else { return "\(who) was due." }
        if !dates.isEmpty {
            return "You promised it for \(Self.joined(dates.map { LocalDay.words($0, .dateTime.weekday(.wide)) }))."
        }
        if case .did = rows[0].promised { return "You promised to." }
        return "You promised."
    }

    func words(_ answer: CheckInAnswer) -> String {
        switch answer {
        case .yes:
            guard kind == .promise else { return "Yes" }
            if case .did = rows[0].promised { return "Yes, I did" }
            return "Yes, it did"
        case .notYet: return "Not yet"
        case .cancelled: return friends.count == 1 ? "\(who) cancelled" : "They cancelled"
        case .letGo: return "Let it go"
        }
    }

    /// What letting go costs, before you save.
    func letGoWarning(flame: Int) -> String {
        LetGoWords.cost(flame: flame, names: friends.map { plainName($0.name) })
    }
}

/// Letting go of a promise, in the check-in or by calling it off on its day or later.
enum LetGoWords {
    /// "This puts out your 22-day flame, and Mom shows Drifting." `flame` is its days while it burns or is paused,
    /// else 0.
    static func cost(flame: Int, names: [String]) -> String {
        let shows = "\(CheckInQuestion.joined(names)) \(names.count == 1 ? "shows" : "show") Drifting"
        return flame > 0 ? "This puts out your \(flame)-day flame, and \(shows)." : "\(shows) until you catch up."
    }
}

extension CheckInStore {
    /// "Good morning" until noon.
    static func greeting(hour: Int) -> String {
        switch hour {
        case 3..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// "Two things from yesterday.", or "Three things from the last few days.".
    func intro(today: String) -> String {
        let yesterday = LocalDay.adding(-1, to: today)
        let from = rows.allSatisfy { $0.day == yesterday } ? "yesterday" : "the last few days"
        return "\(Self.things(questions.count)) from \(from)."
    }

    private static func things(_ count: Int) -> String {
        let words = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        let number = words.indices.contains(count - 1) ? words[count - 1] : "\(count)"
        return "\(number) \(count == 1 ? "thing" : "things")"
    }
}

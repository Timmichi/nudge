import Foundation
import NudgeUI

/// The check-in's words (specs/008-stars-streak, "The morning check-in"; board "How did yesterday go?").
extension CheckInQuestion {
    /// "Mom", or "Mom and Sam" when it's with both.
    var who: String { CheckInWords.joined(friends.map { plainName($0.name) }) }

    /// What you promised, naming everyone it's with, or "Catch up with Leo": a due friend's own words are an idea for
    /// them, and anything you did counts.
    var title: String {
        if kind == .dueDay { return "Catch up with \(who)" }
        let title = rows[0].title
        let names = friends.map { plainName($0.name) }
        guard names.count > 1, !names.dropFirst().contains(where: title.contains), let first = title.range(of: names[0])
        else { return title }
        return title.replacingCharacters(in: first, with: who)
    }

    /// "Mom cancelled", "They cancelled".
    var cancelled: String { friends.count == 1 ? "\(who) cancelled" : "They cancelled" }

    /// Under the title: why it's asked, then what you said.
    func line(_ pick: CheckInPick?, today: String) -> String {
        let daysLate = LocalDay.days(from: day, to: today)
        if kind == .dueDay {
            guard let pick, pick.answer == .yes else {
                guard daysLate == 1 else { return "Was due \(Self.short(day)). Now \(daysLate) days late" }
                return pick == nil ? "Due yesterday" : "Stays on Today, 1 day late"
            }
            guard let kind = pick.countsAs, !daysToPick(today: today).isEmpty else { return "Did it" }
            return "\(kind.did). Which day?"
        }
        if !dates.isEmpty { return "You promised. Tap the days you did" }
        if let pick {
            if pick.answer != .yes { return "Didn’t do it" }
            if !daysToPick(today: today).isEmpty { return "Did it. Which day?" }
        }
        return daysLate == 1 ? "You promised" : "You promised it for \(Self.short(day))"
    }

    /// "Wed".
    static func short(_ day: String) -> String { LocalDay.words(day, .dateTime.weekday(.abbreviated)) }
}

extension LocalDay {
    /// Whole days between two.
    static func days(from first: String, to last: String) -> Int {
        guard let first = utcDate(first), let last = utcDate(last) else { return 0 }
        return Int((last.timeIntervalSince(first) / 86_400).rounded())
    }
}

/// Letting go of a promise by calling it off on its day or later.
enum LetGoWords {
    /// "This puts out your 22-day flame, and Mom shows Drifting." `flame` is its days while it burns or is paused,
    /// else 0.
    static func cost(flame: Int, names: [String]) -> String {
        let shows = "\(CheckInWords.joined(names)) \(names.count == 1 ? "shows" : "show") Drifting"
        return flame > 0 ? "This puts out your \(flame)-day flame, and \(shows)." : "\(shows) until you catch up."
    }
}

/// The words over and under the check-in's rows, from what's picked so far.
struct CheckInWords {
    let questions: [CheckInQuestion]
    let picks: [String: CheckInPick]
    let today: String

    /// "Leo, Mia and Sam".
    static func joined(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }

    private var yesterday: String { LocalDay.adding(-1, to: today) }
    private var isYesterday: Bool { questions.allSatisfy { $0.rows.allSatisfy { $0.day == yesterday } } }
    private func answered(_ answer: CheckInAnswer) -> [CheckInQuestion] {
        questions.filter { picks[$0.id]?.answer == answer }
    }

    /// The first missed day of each question that stays late: one you didn't do, or a repeating promise with a date
    /// you left unticked.
    private var staysLate: [String] {
        questions.compactMap { question in
            guard let pick = picks[question.id] else { return nil }
            return question.rows.filter { pick.given(for: $0, in: question).answer == .notYet }.map(\.day).min()
        }
    }

    /// Friends with nothing left to ask: you did it, or they cancelled.
    private var settled: Set<String> {
        let open = questions.filter { ![.yes, .cancelled].contains(picks[$0.id]?.answer) }
        let all = Set(questions.flatMap { $0.rows.map(\.friendId) })
        return all.subtracting(open.flatMap { $0.rows.map(\.friendId) })
    }

    var title: String {
        guard !isYesterday, let first = questions.map(\.day).min() else { return "How did yesterday go?" }
        return "What happened since \(LocalDay.words(first, .dateTime.weekday(.wide)))?"
    }

    var line: String {
        guard isYesterday else { return "What you did counts for that day." }
        guard questions.allSatisfy({ picks[$0.id] != nil }) else {
            return "Answer \(Self.all(questions.count)) and Today opens."
        }
        if !answered(.yes).isEmpty { return "What you did counts for yesterday." }
        let left = answered(.notYet).count
        guard left > 0 else { return "That’s everything from yesterday." }
        return "You can still do \(left == 1 ? "it" : "them") today."
    }

    /// The quiet button: Didn't for what has no answer yet, or a start over.
    var link: String {
        let open = questions.filter { picks[$0.id] == nil }.count
        if open == 0 { return "Clear my answers" }
        if open < questions.count { return "I didn’t do the rest" }
        return open == 1 ? "I didn’t do it" : "I didn’t do any of these"
    }

    /// "it", "both", "all three", "all 12".
    static func all(_ count: Int) -> String {
        switch count {
        case 1: "it"
        case 2: "both"
        case 3...9: "all \(["three", "four", "five", "six", "seven", "eight", "nine"][count - 3])"
        default: "all \(count)"
        }
    }

    // MARK: The flame

    struct FlameLine: Equatable {
        let words: String
        /// An answer you picked puts it out.
        var warns = false
    }

    /// What the answers do to the flame. `name` gives a friend's name.
    func flame(_ flame: Flame, days: Int, name: (String) -> String?) -> FlameLine {
        let letGo = answered(.letGo)
        guard letGo.isEmpty else { return Self.lettingGo(letGo, days: flame.state == .out ? 0 : days) }
        let notDone = staysLate
        let allPicked = questions.allSatisfy { picks[$0.id] != nil }
        if flame.state == .out {
            if allPicked && notDone.isEmpty {
                return FlameLine(words: "\(wentOut(flame)). Nudge counts those days again with your answers.")
            }
            return FlameLine(words: out(flame, name: name))
        }
        guard days > 0 else { return FlameLine(words: "Your flame starts once nobody is late.") }

        // Late friends still hold the flame, whatever is answered here, when the check-in doesn't ask about them, or
        // they were late before the first day it asks about.
        let asked = Dictionary(questions.flatMap(\.rows).map { ($0.friendId, $0.day) }, uniquingKeysWith: min)
        let others = flame.late.filter { late in
            guard let day = asked[late.friendId] else { return true }
            return late.daysLate > LocalDay.days(from: day, to: today)
        }
        let names = CheckInWords.joined(others.compactMap { name($0.friendId) }.map(plainName))
        if !notDone.isEmpty {
            // It goes out on the third late day, so the second is the last to save it.
            let last =
                (notDone.map { LocalDay.adding(Flame.pausedDays, to: $0) }
                + others.map { LocalDay.adding(Flame.pausedDays - $0.daysLate, to: today) }).min() ?? today
            let by = last <= today ? "today" : LocalDay.words(last, .dateTime.weekday(.wide))
            let also = names.isEmpty ? "" : " and catch up with \(names)"
            return FlameLine(
                words:
                    "Your flame waits at \(days). Do \(Self.all(notDone.count))\(also) by the end of \(by) to keep it.")
        }
        if !names.isEmpty { return FlameLine(words: "Your flame waits at \(days) until you catch up with \(names).") }
        let condition = allPicked ? "" : " if you did \(Self.all(questions.count))"
        return FlameLine(words: "Your \(days)-day flame keeps going\(condition).")
    }

    /// The longest the line can become with one tap more, so it keeps that much room.
    func flameRoom(_ flame: Flame, days: Int, name: (String) -> String?) -> [String] {
        [CheckInAnswer.notYet, .letGo].map { answer in
            let picks = questions.map { ($0.id, CheckInPick(answer: $0.kind == .promise ? answer : .notYet)) }
            return CheckInWords(questions: questions, picks: Dictionary(uniqueKeysWithValues: picks), today: today)
                .flame(flame, days: days, name: name).words
        }
    }

    private static func lettingGo(_ questions: [CheckInQuestion], days: Int) -> FlameLine {
        let names = questions.flatMap(\.friends).map { plainName($0.name) }
        let who = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let shows = "\(CheckInWords.joined(who)) \(who.count == 1 ? "shows" : "show") Drifting"
        guard days > 0 else { return FlameLine(words: "\(shows) until you catch up.") }
        let what = questions.count == 1 ? "Letting this go puts" : "Letting these go puts"
        return FlameLine(words: "\(what) out your \(days)-day flame, and \(shows).", warns: true)
    }

    /// The day it went out: the longest late friend's third late day.
    private func outDay(_ flame: Flame) -> String? {
        guard let late = flame.late.first?.daysLate, late > Flame.pausedDays, late <= 9 else { return nil }
        return LocalDay.adding(Flame.pausedDays + 1 - late, to: today)
    }

    /// "Your flame went out on Saturday", "Your flame went out today".
    private func wentOut(_ flame: Flame) -> String {
        guard let day = outDay(flame) else { return "Your flame is out" }
        guard day != today else { return "Your flame went out today" }
        return "Your flame went out on \(LocalDay.words(day, .dateTime.weekday(.wide)))"
    }

    private func out(_ flame: Flame, name: (String) -> String?) -> String {
        let longest = flame.late.filter { $0.daysLate == flame.late.first?.daysLate && !settled.contains($0.friendId) }
        let names = longest.compactMap { name($0.friendId) }.map(plainName)
        guard !names.isEmpty else { return "Your flame is out. It starts again on the next day nobody is late." }
        let who = CheckInWords.joined(names)
        guard outDay(flame) != nil else { return "Your flame is out. Catch up with \(who) to start a new one." }
        return "\(wentOut(flame)), when \(who) \(names.count == 1 ? "was" : "were") \(Flame.pausedDays + 1) days late."
    }
}

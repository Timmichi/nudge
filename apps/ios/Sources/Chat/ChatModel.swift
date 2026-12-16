import Foundation
import NudgeUI

/// A card Nudge proposed in the chat, as the phone keeps it (spec 010, "The AI calls"): a promise, a reminder or a note
/// line, in the API's words. Nothing is saved until its button is tapped.
struct ProposedCard: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case promise, reminder, note }

    struct Ping: Codable, Equatable, Sendable {
        /// "2026-12-18"
        let day: String
        /// "18:00"
        let time: String
    }

    var kind: Kind
    /// A promise's or reminder's words, or a note's line.
    var what: String
    var details: String
    /// A promise's day, or the day a reminder's thing happens ("2026-12-18"); nil when none.
    var day: String?
    /// A promise's time ("19:00"); nil for none.
    var time: String?
    /// A promise's kind, as the API words it ("meet_up").
    var countsAs: String
    var friendIds: [String]
    /// Names that aren't exactly one of your friends: "Who is Lily?".
    var unknownNames: [String]
    var pings: [Ping]
    /// What Nudge couldn't tell ("what", "day", "friends", "pings"): the card waits for it.
    var needed: [String]
    /// The id its save sends (a promise's id, or an action id). New whenever the card changes, so a save that got no
    /// answer for the old fields is never taken as the new fields saved (from /code-review).
    var saveId = UUID().uuidString

    var kindOfPromise: CountsAs { CountsAs(rawValue: countsAs) ?? .meetUp }

    /// The card can be saved: nothing needed, no stranger on it, a promise has its day and a reminder a ping.
    var ready: Bool {
        guard needed.isEmpty, unknownNames.isEmpty, !what.isEmpty else { return false }
        switch kind {
        case .promise: return day != nil
        case .reminder: return !pings.isEmpty
        case .note: return true
        }
    }

    /// The same card from a message: the one a change in place replaces. Same kind and the same words, with a friend
    /// in common or nobody on either ("make it Sunday" and "add Sam" keep "Dinner with Noah"). New words are a new card
    /// ("also coffee with Noah"): an extra card is easy to leave, a lost one isn't (from the Claude review).
    func isSameThing(as other: ProposedCard) -> Bool {
        guard kind == other.kind, what.lowercased() == other.what.lowercased() else { return false }
        if friendIds.isEmpty && other.friendIds.isEmpty { return true }
        return !Set(friendIds).isDisjoint(with: other.friendIds)
    }
}

/// One thing in the chat, kept on the phone until New chat or 3 AM (spec 010, "One running chat").
struct ChatItem: Codable, Equatable, Identifiable, Sendable {
    /// What a message changed on a card already in the chat, so Undo can put it back.
    struct Change: Codable, Equatable, Sendable {
        let words: String
        let cardId: UUID
        let before: ProposedCard
        /// The card as this message left it: Undo only puts it back while it's still so.
        let after: ProposedCard
        var undone = false
    }

    enum Body: Codable, Equatable, Sendable {
        /// What you sent. `answered`: Nudge answered it, so it goes back as context; anything it refused never does.
        case you(text: String, answered: Bool, change: Change?)
        /// Nudge's line. `turn`: the line and its cards as the next message sends them back; nil for the app's own
        /// fixed lines, which never go back.
        case nudge(line: String, fromAI: Bool, turn: String?)
        /// A card, and once saved the one line it becomes ("Promised · Dinner with Noah · Fri 7 PM").
        case card(ProposedCard, saved: String?)
        /// Suggestion chips (a new chat, or under the off-topic line).
        case suggestions([String])
    }

    var id = UUID()
    var body: Body
}

/// The chat's words that aren't the model's (spec 010, "Fixed words"), and how the app words a change.
enum ChatWords {
    static let offTopic = "I can only help with your friends and plans: promises, reminders, notes, ideas and texts."
    static let cannotHelp = "I can't help with that one. You can still make it by hand with ＋ Promise or ＋ Reminder."
    static let paused =
        "Nudge is taking a break until 3 AM. You can still make things by hand with ＋ Promise or ＋ Reminder."
    static let savedAsNote = "Saved as a note for now"
    static let unreachable = "Couldn't reach Nudge · Try again"
    static let tooMany = "That's 5 messages in a minute. Wait a minute, then send it again."
    static let noteFull = "Today's note is full. Your words weren't saved."
    static let couldntSaveNote = "Couldn't save it as a note · Send it again"
    static let couldntSave = "Couldn't save · Try again"
    static let changedSince = "That card changed again since. Undo its newest change first."
    static let feedbackSoon = "Sending feedback from the chat comes in the next update."

    /// The three a new chat offers, different each time, with your friends' names where it can (spec 010, item 11).
    static func suggestions(friends: [String]) -> [String] {
        var names = friends.shuffled()
        let first = names.popLast() ?? "Noah"
        let second = names.popLast() ?? "Mom"
        let third = names.popLast() ?? "Sam"
        let all = [
            "Dinner with \(first) Friday at 7", "Remind me to call \(second) Sunday", "Ideas for \(third)",
            "Coffee with \(second) next week", "Remind me about \(first)'s birthday", "\(third) got the job",
        ]
        return Array(all.shuffled().prefix(3))
    }

    /// What a change did to a card, said in a few words: "Moved to Sun", "Added Sam", "Time 8 AM". Two at most, then
    /// "and more".
    static func change(from before: ProposedCard, to after: ProposedCard, today: String, name: (String) -> String)
        -> String
    {
        var parts: [String] = []
        if before.day != after.day, let day = after.day { parts.append("Moved to \(dayWords(day, today: today))") }
        if before.time != after.time { parts.append(after.time.map { "Time \(PromiseItem.clock($0))" } ?? "No time") }
        let added = after.friendIds.filter { !before.friendIds.contains($0) }.map(name)
        let removed = before.friendIds.filter { !after.friendIds.contains($0) }.map(name)
        if !added.isEmpty { parts.append("Added \(PromiseItem.joined(added))") }
        if !removed.isEmpty { parts.append("Took off \(PromiseItem.joined(removed))") }
        if before.countsAs != after.countsAs && after.kind == .promise {
            parts.append("Now a \(after.kindOfPromise.title.lowercased())")
        }
        // Only a reminder card shows its pings (a promise's wait for spec 012), and a new time is worth words.
        if after.kind == .reminder, before.pings.map(\.time) != after.pings.map(\.time), let ping = after.pings.first {
            parts.append("Reminder \(PromiseItem.clock(ping.time))")
        }
        if before.what != after.what { parts.append("New words") }
        if before.details != after.details { parts.append("New details") }
        if parts.isEmpty { return "No change" }
        return parts.count > 2 ? parts.prefix(2).joined(separator: ", ") + " and more" : parts.joined(separator: ", ")
    }

    /// "Today", "Sat 28" within the next week, "Sat, Dec 19" after, as the promise card words a day.
    static func dayWords(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day <= LocalDay.adding(6, to: today) { return LocalDay.words(day, .dateTime.weekday(.abbreviated).day()) }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// A card as Nudge reads it back in the next message's turns, so "make it Sunday" knows what "it" is.
    static func turn(_ card: ProposedCard, name: (String) -> String) -> String {
        var words = "\(card.kind.rawValue): \"\(card.what)\""
        let people = card.friendIds.map(name) + card.unknownNames
        if !people.isEmpty { words += ", with \(PromiseItem.joined(people))" }
        if let day = card.day { words += card.kind == .reminder ? ", happens \(day)" : ", on \(day)" }
        if let time = card.time { words += " at \(time)" }
        if card.kind == .promise { words += ", counts as \(card.countsAs)" }
        if !card.pings.isEmpty {
            words += ", pings " + card.pings.map { "\($0.day) \($0.time)" }.joined(separator: ", ")
        }
        if !card.details.isEmpty { words += ", details \"\(card.details)\"" }
        return words
    }
}

/// The Nudge day the chat belongs to: it starts fresh at 3 AM (spec 010, "One running chat").
enum ChatDay {
    static func of(_ now: Date, calendar: Calendar = .current) -> String {
        let shifted = calendar.date(byAdding: .hour, value: -3, to: now) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// Splits words into lines today's note can hold (spec 010, decision 9): at line breaks and sentence ends, each at
/// most 500 characters; a longer sentence at its last space before 500, or at 500 if there's none. Every character is
/// kept but the spaces between lines.
enum NoteLines {
    static let longest = 500

    static func split(_ text: String) -> [String] {
        var lines: [String] = []
        for paragraph in text.split(whereSeparator: \.isNewline) {
            var sentence = ""
            for character in paragraph {
                sentence.append(character)
                if ".!?".contains(character) {
                    lines += cut(sentence)
                    sentence = ""
                }
            }
            lines += cut(sentence)
        }
        return lines
    }

    /// Lengths count as the server counts them, in UTF-16 units (an emoji is two).
    private static func cut(_ sentence: String) -> [String] {
        var rest = Substring(sentence.trimmingCharacters(in: .whitespaces))
        var lines: [String] = []
        while rest.utf16.count > longest {
            let head = rest.prefix(utf16: longest)
            let end = head.lastIndex(of: " ") ?? head.endIndex
            lines.append(String(rest[..<end]))
            rest = rest[end...].drop { $0 == " " }
        }
        if !rest.isEmpty { lines.append(String(rest)) }
        return lines
    }
}

extension StringProtocol {
    /// The longest start that's at most `units` UTF-16 units, never cutting a character in two.
    func prefix(utf16 units: Int) -> SubSequence {
        var used = 0
        var end = startIndex
        for index in indices {
            used += self[index].utf16.count
            if used > units { break }
            end = self.index(after: index)
        }
        return self[..<end]
    }
}

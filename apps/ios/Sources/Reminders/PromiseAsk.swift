import Foundation
import NudgeUI

/// The one question after a new reminder about a friend is saved (Tim, 2026-12-22), worked out on the phone from its
/// words, with no AI: getting something for them asks "Also promise to give it to Sam?"; calling, texting, visiting or
/// meeting them asks "Make this a promise instead?"; anything else asks nothing.
struct PromiseAsk: Equatable {
    /// `also` keeps the reminder; `instead` replaces it.
    enum Kind { case also, instead }

    let kind: Kind
    /// The promise it would make.
    let text: String
    let details: String
    let countsAs: CountsAs

    /// nil: nothing to ask.
    init?(about reminder: ReminderItem, friend: FriendItem) {
        let words = Words(reminder.what)
        guard let verb = words.verb else { return nil }
        let friendName = plainName(friend.name)
        if let countsAs = Self.instead[words.all[verb].key], reminder.day != nil,
            words.does(verb, with: friend)
        {
            let said = words.from(verb)
            let text = Self.cut(said)
            let details = text == said ? reminder.details : Self.joined(reminder.what, reminder.details)
            // Never words lost: with no room for them in the details, nothing is asked.
            guard TypedLimit.details.fitted(details) == details else { return nil }
            (kind, self.text, self.details, self.countsAs) = (.instead, text, details, countsAs)
        } else if let thing = words.thing(after: verb, for: friend) {
            let give = thing.map { "Give \(friendName) \($0)" }.flatMap { WhatField.fitted($0) == $0 ? $0 : nil }
            kind = .also
            text = give ?? WhatField.fitted("Give it to \(friendName)")
            // "Give it to Sam" doesn't say what, so its details do.
            details = give == nil ? reminder.what : ""
            countsAs = .give
        } else {
            return nil
        }
    }

    private static let instead: [String: CountsAs] = ["call": .call, "text": .text, "visit": .meetUp, "meet": .meetUp]

    /// A promise's title is shorter than a reminder's: cut after a whole word when there is one.
    private static func cut(_ said: String) -> String {
        let fitted = WhatField.fitted(said)
        guard fitted != said, !said.dropFirst(fitted.count).hasPrefix(" "),
            let space = fitted.lastIndex(where: \.isWhitespace)
        else { return fitted.trimmingCharacters(in: .whitespacesAndNewlines) }
        return fitted[..<space].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A shortened title's whole line, as you typed it, then the reminder's own details.
    private static func joined(_ what: String, _ details: String) -> String {
        details.isEmpty ? what : "\(what)\n\n\(details)"
    }
}

/// A reminder's words, one by one.
private struct Words {
    struct Word {
        /// As typed.
        let typed: String
        /// Lower case, with no accents, marks around it or 's.
        let key: String
        let possessive: Bool
        /// A comma, full stop or new line comes after it: what follows is another thought.
        let ends: Bool
    }

    let all: [Word]

    init(_ text: String) {
        all = text.split(whereSeparator: \.isNewline).flatMap { line in
            let typed = line.split(whereSeparator: \.isWhitespace).map(String.init)
            return typed.enumerated().map { at, word in
                let bare = word.replacingOccurrences(of: "’", with: "'")
                    .trimmingCharacters(in: .alphanumerics.inverted)
                    .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                let possessive = bare.hasSuffix("'s")
                return Word(
                    typed: word, key: possessive ? String(bare.dropLast(2)) : bare, possessive: possessive,
                    ends: at == typed.count - 1 || ".,;:!?".contains(word.last ?? " "))
            }
        }
    }

    /// What it starts by doing, after "Remember to" and the like; for "pick up" the "up". nil when it's no verb asked
    /// about, or "don't".
    var verb: Int? {
        var at = 0
        while at < all.count, Self.leadIns.contains(all[at].key) {
            if all[at].key.hasPrefix("don"), at + 1 == all.count || all[at + 1].key != "forget" { return nil }
            at += 1
        }
        guard at < all.count else { return nil }
        if all[at].key == "pick", at + 1 < all.count, all[at + 1].key == "up" { return at + 1 }
        return Self.verbs.contains(all[at].key) ? at : nil
    }

    /// Whether calling, texting, visiting or meeting is with `friend`: not "Call off the party", "Call Sam's mom", "Call
    /// the plumber about Sam" nor "Call mom before Sam lands". Words that don't name them are, since the card was opened
    /// with them.
    func does(_ verb: Int, with friend: FriendItem) -> Bool {
        let rest = Array(all[(verb + 1)...])
        if let next = rest.first?.key, next == "off" || (next == "in" && all[verb].key == "call") { return false }
        guard let name = Self.find(friend, in: rest) else { return true }
        // "Visit Sam's" is Sam's place; "Call Sam's mom" is someone else.
        if rest[name.upperBound - 1].possessive, name.upperBound < rest.count, !rest[name.upperBound - 1].ends,
            !Self.stops.contains(rest[name.upperBound].key)
        {
            return false
        }
        let before = rest[..<name.lowerBound]
        if let last = before.last?.key, ["for", "from", "to", "of"].contains(last) { return false }
        return !before.contains { $0.ends || Self.elsewhere.contains($0.key) }
    }

    /// The words from there on, with a capital.
    func from(_ at: Int) -> String {
        let said = all[at...].map(\.typed).joined(separator: " ")
        return said.prefix(1).uppercased() + said.dropFirst()
    }

    /// What you're getting for `friend`: "the jersey" in "Pick up Sam's jersey", "the cake" in "Order a cake for Sam".
    /// `.some(nil)` when it's for them but the words don't say it simply ("Get the thing Sam wanted"); nil when it isn't
    /// something to give them ("Pick up Sam", "Get milk from Sam", "Get back to Sam").
    func thing(after verb: Int, for friend: FriendItem) -> String?? {
        guard Self.getting.contains(all[verb].key) else { return nil }
        let rest = Array(all[(verb + 1)...])
        guard let first = rest.first, all[verb].key != "get" || !Self.gettingAnywhere.contains(first.key) else {
            return nil
        }
        guard let name = Self.find(friend, in: rest) else { return .some(Self.named(rest)) }
        let last = rest[name.upperBound - 1]
        if name.lowerBound == 0 {
            let after = Array(rest[name.upperBound...])
            // "Pick up Sam", "Pick up Sam at 5", "Get Sam from the airport": it's Sam who's being got.
            guard let next = after.first, !last.ends, !Self.stops.contains(next.key),
                last.possessive || !Self.notAThing.contains(next.key)
            else { return nil }
            // "Pick up Sam's kids", "Buy Sam's mom flowers": someone else's hands, or someone.
            let thing = after.prefix { !Self.stops.contains($0.key) }
            guard !thing.contains(where: { Self.people.contains($0.key) }) else { return nil }
            return .some(Self.named(after))
        }
        let before = rest[name.lowerBound - 1]
        let earlier = rest[..<name.lowerBound]
        guard !Self.otherwise.contains(before.key), !earlier.contains(where: { $0.ends || Self.joins.contains($0.key) })
        else { return nil }
        // "Get tickets to Sam's show" goes nowhere near Sam's hands.
        if before.key == "to", last.possessive { return nil }
        return .some(["for", "to"].contains(before.key) ? Self.named(Array(earlier.dropLast())) : nil)
    }

    /// "the jersey", up to when or where; nil when it isn't one simple thing.
    private static func named(_ words: [Word]) -> String? {
        var thing = Array(words.prefix { !stops.contains($0.key) })
        guard let first = thing.first, !vague.contains(first.key) else { return nil }
        let own = first.key == "my"
        if own || articles.contains(first.key) { thing.removeFirst() }
        guard let last = thing.last, !thing.contains(where: { joins.contains($0.key) || $0.key == "for" }),
            !thing.contains(where: { articles.contains($0.key) }),
            !thing.dropLast().contains(where: \.ends)
        else { return nil }
        let end = last.typed.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
        guard !end.isEmpty else { return nil }
        return ([own ? "my" : "the"] + thing.dropLast().map(\.typed) + [end]).joined(separator: " ")
    }

    private static func find(_ friend: FriendItem, in words: [Word]) -> Range<Int>? {
        let names = NamedFriend.names(of: friend)
        for at in words.indices {
            let here = names.filter { name in
                name.count <= words.count - at && zip(name, words[at...]).allSatisfy { $0 == $1.key }
            }
            if let longest = here.map(\.count).max() { return at..<(at + longest) }
        }
        return nil
    }

    private static let leadIns: Set<String> = [
        "please", "remember", "to", "don't", "dont", "forget", "i", "need", "have", "gotta", "must", "should", "go",
    ]
    private static let getting: Set<String> = ["get", "buy", "order", "up"]
    private static let verbs: Set<String> = ["get", "buy", "order", "call", "text", "visit", "meet"]
    /// "Get back to Sam", "Get ready for Sam's party": nothing is being got.
    private static let gettingAnywhere: Set<String> = [
        "back", "to", "together", "ready", "in", "on", "out", "up", "along", "going", "home", "started", "there",
        "over", "off", "rid", "better",
    ]
    /// Right after the friend's name: "Get Sam home", "Get Sam to call".
    private static let notAThing: Set<String> = gettingAnywhere.union(["and", "for", "with"])
    /// Right before it: the thing comes from Sam, or is about Sam, and isn't for Sam.
    private static let otherwise: Set<String> = [
        "from", "at", "with", "by", "of", "about", "than", "like", "near", "before", "after", "when", "if", "until",
        "till", "because", "in", "on",
    ]
    /// Between "Call" and the friend: the call is to someone else, and Sam only comes up in it.
    private static let elsewhere: Set<String> = [
        "about", "before", "after", "when", "while", "if", "until", "till", "because", "than", "like",
    ]
    private static let people: Set<String> = [
        "mom", "mum", "mother", "dad", "father", "parents", "brother", "sister", "wife", "husband", "partner",
        "boyfriend", "girlfriend", "fiance", "fiancee", "son", "daughter", "kid", "kids", "child", "children", "baby",
        "cousin", "aunt", "uncle", "grandma", "grandpa", "grandmother", "grandfather", "family", "friend", "friends",
        "roommate", "boss", "dog", "cat",
    ]
    private static let joins: Set<String> = ["and", "&", "", "or", "then"]
    private static let articles: Set<String> = ["a", "an", "some", "the", "his", "her", "their"]
    private static let vague: Set<String> = [
        "something", "anything", "it", "them", "that", "those", "these", "one", "stuff", "whatever", "what",
    ]
    /// Where the thing ends and when or where begins.
    private static let stops: Set<String> = [
        "today", "tomorrow", "tonight", "by", "before", "after", "on", "at", "from", "this", "next", "in", "when",
        "while", "if", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
}

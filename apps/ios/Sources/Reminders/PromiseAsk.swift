import Foundation
import NudgeUI

/// The one question after a new reminder about a friend is saved (Tim, 2026-12-22; all seven kinds since 2026-12-26),
/// worked out on the phone from its words, with no AI: getting something for them asks "Also promise to give it to Sam?";
/// texting, calling, praying for, playing with, giving to, helping or meeting them asks "Make this a promise instead?";
/// anything else asks nothing. When unsure it asks nothing too: a missed question costs little, and a nonsense one looks
/// broken.
struct PromiseAsk: Equatable {
    /// `also` keeps the reminder; `instead` replaces it.
    enum Kind { case also, instead }

    let kind: Kind
    /// The promise it would make.
    let text: String
    let details: String
    let countsAs: CountsAs

    /// nil: nothing to ask. A card opened from a friend's menu is about them, but asks only when its words name them too.
    init?(about reminder: ReminderItem, friend: FriendItem) {
        let words = Words(reminder.what)
        guard NamedFriend(in: reminder.what, friends: [friend]).only == friend.id, let verb = words.verb
        else { return nil }
        let friendName = plainName(friend.name)
        if let countsAs = words.kind(of: verb, with: friend), reminder.day != nil {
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

    /// What doing it is with `friend`, from the reminder's words ("Call Sam" is a call); nil when they don't say.
    static func kind(of reminder: ReminderItem, friend: FriendItem) -> CountsAs? {
        let words = Words(reminder.what)
        return words.verb.flatMap { words.kind(of: $0, with: friend) }
    }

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

        /// A number or time, brackets, or something nobody hands over.
        var unsure: Bool {
            typed.contains { $0.isNumber || "()[]{}".contains($0) } || Words.notGiven.contains(key)
        }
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
        // "Get coffee with Sam" is coffee, "Get coffee for Sam" is getting it.
        if ["get", "grab"].contains(all[at].key), at + 2 < all.count, all[at + 2].key == "with",
            Self.together.contains(all[at + 1].key)
        {
            return at + 1
        }
        return Self.getting.contains(all[at].key) || Self.doing[all[at].key] != nil ? at : nil
    }

    /// Which of the seven kinds doing `verb` with `friend` is (nudge-rebuild-spec.md, "Counts as"); nil when it isn't
    /// with them.
    func kind(of verb: Int, with friend: FriendItem) -> CountsAs? {
        guard let kind = Self.doing[all[verb].key], does(verb, with: friend) else { return nil }
        let rest = Array(all[(verb + 1)...])
        guard Self.handing.contains(all[verb].key), let name = Self.find(friend, in: rest) else { return kind }
        // "Give Sam the keys before I call mom": the thing ends where the next thought starts.
        let thing = (name.lowerBound == 0 ? rest[name.upperBound...] : rest[..<(name.lowerBound - 1)])
            .prefix { !Self.stops.contains($0.key) && !Self.elsewhere.contains($0.key) }
        let keys = Set(thing.map(\.key))
        if keys.contains("visit") { return .meetUp }
        // "Pay Sam" says enough; "Pay attention to Sam" isn't money.
        if all[verb].key == "pay" { return keys.isDisjoint(with: Self.notGiven) ? kind : nil }
        // "Give Sam" and "Bring Sam home" don't give him anything.
        guard let first = thing.first, !Self.notAThing.contains(first.key) else { return nil }
        // "The ring" is a ring.
        let aRing = zip(thing, thing.dropFirst()).contains { $0.key == "a" && $1.key == "ring" }
        if aRing || !keys.isDisjoint(with: ["call", "shout"]) { return .call }
        if !keys.isDisjoint(with: ["hand", "ride", "lift"]) { return .help }
        if all[verb].key == "send" { return keys.isDisjoint(with: Self.posted) ? .text : .give }
        return keys.isDisjoint(with: Self.notGiven.union(["hug", "space", "time", "credit"])) ? .give : nil
    }

    /// Whether what `verb` does is with or for `friend`: not "Call off the party", "Call Sam's mom", "Call
    /// the plumber about Sam" nor "Call the plumber Sam likes".
    private func does(_ verb: Int, with friend: FriendItem) -> Bool {
        let rest = Array(all[(verb + 1)...])
        guard let name = Self.find(friend, in: rest), let next = rest.first?.key, next != "off",
            next != "in" || all[verb].key != "call"
        else { return false }
        // "Visit Sam's" is Sam's place; "Call Sam's mom" is someone else.
        if rest[name.upperBound - 1].possessive, name.upperBound < rest.count, !rest[name.upperBound - 1].ends,
            !Self.stops.contains(rest[name.upperBound].key)
        {
            return false
        }
        let before = rest[..<name.lowerBound]
        let key = all[verb].key
        guard let last = before.last else { return Self.alwaysAfter[key] == nil && !Self.together.contains(key) }
        // "Call back Sam", "Meet up with Sam", "Call mom and Sam", "Call to wish Sam luck"; not "Call the bank with Sam" nor
        // "Call to book Sam a haircut".
        let kind = Self.doing[key]
        let calls = kind == .call || kind == .text && key != "check"
        let fits: Bool
        if let after = Self.alwaysAfter[key] {
            fits = after.contains(last.key)
        } else if Self.together.contains(key) {
            fits = last.key == "with"
        } else if Self.handing.contains(key) || Self.writing.contains(key) {
            fits = ["to", "and", "&"].contains(last.key)
        } else if kind == .help {
            fits = ["and", "&"].contains(last.key)
        } else {
            fits = Self.beforeThem.contains(last.key) && !(calls && last.key == "with" && before.count > 1)
        }
        return (fits || (calls && before.count == 2 && next == "to" && Self.saying.contains(last.key)))
            && !before.contains { $0.ends } && !before.dropLast().contains { Self.elsewhere.contains($0.key) }
    }

    /// The words from there on, with a capital.
    func from(_ at: Int) -> String {
        let said = all[at...].map(\.typed).joined(separator: " ")
        return said.prefix(1).uppercased() + said.dropFirst()
    }

    /// What you're getting for `friend`: "the jersey" in "Pick up Sam's jersey", "the cake" in "Order a cake for Sam".
    /// `.some(nil)` when it's for them but isn't one simple thing ("Get Sam bread and milk"); nil when it isn't something
    /// to give them ("Pick up Sam", "Get milk from Sam", "Get back to Sam").
    func thing(after verb: Int, for friend: FriendItem) -> String?? {
        guard Self.getting.contains(all[verb].key) else { return nil }
        let rest = Array(all[(verb + 1)...])
        guard let first = rest.first, all[verb].key != "get" || !Self.gettingAnywhere.contains(first.key),
            let name = Self.find(friend, in: rest)
        else { return nil }
        let last = rest[name.upperBound - 1]
        let after = last.ends ? [] : Array(rest[name.upperBound...])
        // "Sam's jersey", "Sam's mom flowers", "for Sam's birthday": what Sam's is, up to when or where.
        let theirs = after.prefix { !Self.stops.contains($0.key) }
        guard !last.possessive || !theirs.contains(where: { Self.people.contains($0.key) }) else { return nil }
        let thing: [Word]
        if name.lowerBound == 0 {
            // "Pick up Sam", "Get Sam at 5", "Get Sam home": it's Sam who's being got, always so for "Pick up Sam".
            guard let next = theirs.first,
                last.possessive || (all[verb].key != "up" && !Self.notAThing.contains(next.key))
            else { return nil }
            thing = after
        } else {
            let earlier = rest[..<(name.lowerBound - 1)]
            // Only "for Sam" is for Sam: not "tires Sam recommended", "a ride to Sam", nor "stamps to mail a card for Sam".
            guard rest[name.lowerBound - 1].key == "for",
                !earlier.contains(where: { $0.ends || $0.key == "to" || Self.notInAThing.contains($0.key) }),
                // "For Sam's birthday" is for Sam too; "for Sam's party" may be for you to wear.
                !last.possessive || theirs.contains(where: { Self.occasions.contains($0.key) })
            else { return nil }
            thing = Array(earlier)
        }
        // "Buy Sam flowers 5pm", "Get Sam's number": a time, a note in brackets, or nothing you'd hand over.
        guard !thing.prefix(while: { !Self.stops.contains($0.key) }).contains(where: \.unsure) else { return nil }
        return .some(Self.named(thing))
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
    /// What each word is as one of the seven kinds, when it's done with or for a friend.
    private static let doing: [String: CountsAs] = {
        var kinds: [String: CountsAs] = [
            "call": .call, "phone": .call, "ring": .call, "facetime": .call, "text": .text, "check": .text,
            "think": .thinkOfThem, "pray": .thinkOfThem, "play": .play, "help": .help, "visit": .meetUp,
            "meet": .meetUp, "see": .meetUp, "hang": .meetUp,
        ]
        for word in writing { kinds[word] = .text }
        for word in handing { kinds[word] = .give }
        for word in together { kinds[word] = .meetUp }
        return kinds
    }()
    private static let writing: Set<String> = [
        "message", "email", "dm", "write", "reply", "wish", "thank", "congratulate",
    ]
    /// A thing goes to the friend, right after their name or "to Sam". Sending is a text, unless it comes in the post.
    private static let handing: Set<String> = ["give", "lend", "bring", "pay", "send"]
    private static let posted: Set<String> = [
        "card", "postcard", "letter", "gift", "present", "flowers", "package", "parcel", "money", "cash", "cake",
        "cookies", "book",
    ]
    /// "Lunch with Sam", "Have dinner with Sam": always "with".
    private static let together: Set<String> = [
        "breakfast", "brunch", "lunch", "dinner", "coffee", "drinks", "movie", "movies", "walk", "hike", "run",
    ]
    /// Right before the friend, always: "Pray for Sam", "Check in on Sam".
    private static let alwaysAfter: [String: Set<String>] = [
        "think": ["of", "about"], "pray": ["for"], "check": ["on", "with"], "hang": ["with"],
    ]
    /// "Get back to Sam", "Get ready for Sam's party": nothing is being got.
    private static let gettingAnywhere: Set<String> = [
        "back", "to", "together", "ready", "in", "on", "out", "up", "along", "going", "home", "started", "there",
        "over", "off", "rid", "better", "dressed", "changed", "excited",
    ]
    /// Right after the friend's name: "Get Sam home", "Get Sam to call".
    private static let notAThing: Set<String> = gettingAnywhere.union(["and", "for", "with"])
    /// Right before the friend when it's them you call, text, visit or meet.
    private static let beforeThem: Set<String> = ["with", "back", "up", "and", "&"]
    /// "Call to wish Sam luck": said to the friend, on the call.
    private static let saying: Set<String> = ["wish", "thank", "congratulate", "ask", "tell"]
    /// Between "Call" and the friend: the call is to someone else, and Sam only comes up in it.
    private static let elsewhere: Set<String> = [
        "about", "before", "after", "when", "while", "if", "until", "till", "because", "than", "like",
    ]
    /// Between "Get" and "for Sam": something else is going on than getting one thing.
    private static let notInAThing = joins.union(elsewhere)
    private static let occasions: Set<String> = [
        "birthday", "bday", "christmas", "xmas", "graduation", "anniversary", "housewarming",
    ]
    fileprivate static let notGiven: Set<String> = [
        "number", "address", "email", "advice", "opinion", "thoughts", "permission", "approval", "help", "answer",
        "attention", "haircut", "ride",
    ]
    private static let people: Set<String> = [
        "mom", "mum", "mother", "dad", "father", "parents", "brother", "sister", "wife", "husband", "partner",
        "boyfriend", "girlfriend", "fiance", "fiancee", "son", "daughter", "kid", "kids", "child", "children", "baby",
        "cousin", "aunt", "uncle", "grandma", "grandpa", "grandmother", "grandfather", "family", "friend", "friends",
        "roommate", "boss", "coworker", "colleague", "teacher", "neighbor", "neighbour", "niece", "nephew",
        "grandparents", "twins", "dog", "cat",
    ]
    private static let joins: Set<String> = ["and", "&", "", "or", "then"]
    private static let articles: Set<String> = ["a", "an", "some", "the", "his", "her", "their"]
    private static let vague: Set<String> = [
        "something", "anything", "it", "them", "that", "those", "these", "one", "stuff", "whatever", "what",
    ]
    /// Where the thing ends and when or where begins.
    private static let stops: Set<String> = [
        "today", "tomorrow", "tonight", "by", "before", "after", "on", "at", "from", "this", "next", "in", "when",
        "while", "if", "then", "until", "till", "around", "near", "outside", "inside", "early", "late", "later", "soon",
        "now", "asap", "noon", "midnight", "tmrw", "tmr", "tmw", "tonite", "mon", "tue", "tues", "wed", "thu", "thur",
        "thurs", "fri", "sat", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
}

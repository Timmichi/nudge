import Foundation

/// Which of your friends a reminder's words name, so their face can appear by itself (Tim, 2026-12-22). Worked out on
/// the phone from whole words: "Sam" is never found in "same" or "Samantha". When it can't be sure, nobody: a missing
/// face costs a word, a wrong one is about the wrong friend.
struct NamedFriend: Equatable {
    /// The one friend the words name; nil for none, for two different friends, and for a name two friends share.
    let only: String?
    /// Every friend the words could mean, the unsure ones too.
    let anyone: Set<String>

    init(in words: String, friends: [FriendItem]) {
        let said = Self.split(words)
        let called = friends.flatMap { friend in Self.names(of: friend).map { (id: friend.id, name: $0) } }
        var mentions: [Set<String>] = []
        var at = 0
        while at < said.count {
            // The longest name starting here wins: "Sam K" is Sam Kim, whoever else is a Sam.
            let here = called.filter { Self.starts($0.name, said, at: at) }
            guard let longest = here.map(\.name.count).max() else {
                at += 1
                continue
            }
            mentions.append(Set(here.filter { $0.name.count == longest }.map(\.id)))
            at += longest
        }
        // Someone named for certain settles a shared first name elsewhere: "Call Sam Kim, then text Sam a photo".
        let certain = mentions.filter { $0.count == 1 }.reduce(into: Set<String>()) { $0.formUnion($1) }
        let settled = mentions.allSatisfy { !$0.isDisjoint(with: certain) }
        only = certain.count == 1 && settled ? certain.first : nil
        anyone = mentions.reduce(into: Set<String>()) { $0.formUnion($1) }
    }

    /// The ways a friend is written: "Sam", "Sam K", "Sam Kim", "Samuel Lee Kim". A name of only emoji has none.
    static func names(of friend: FriendItem) -> Set<[String]> {
        let first = plainName(friend.firstName)
        let last = plainName(friend.lastName ?? "")
        let written = [first, plainName(friend.name), "\(first) \(last)", plainName(friend.fullName)]
        // A first name of one letter is too little to go by.
        return Set(written.map { split($0).map(\.text) }.filter { $0.count > 1 || ($0.first?.count ?? 0) > 1 })
    }

    private static func starts(_ name: [String], _ said: [Word], at: Int) -> Bool {
        guard at + name.count <= said.count, zip(name, said[at...]).allSatisfy({ $0 == $1.text }) else { return false }
        guard name.count == 1, everydayWords.contains(name[0]) else { return true }
        // A name that is also a word ("Will", "Grace") counts only when written as a name: a capital that isn't there
        // because it starts a sentence. "Grace's birthday" is hers either way.
        let word = said[at]
        guard word.capital, !word.startsSentence || word.possessive else { return false }
        return !(months.contains(name[0]) && isDate(said, at: at))
    }

    /// "May 5", "5 May", "in May", "next April".
    private static func isDate(_ said: [Word], at: Int) -> Bool {
        let near = [at - 1, at + 1].filter(said.indices.contains).map { said[$0].text }
        return said[at].startsSentence || near.contains { $0.first?.isNumber ?? false }
            || (at > 0 && beforeMonths.contains(said[at - 1].text))
    }

    private struct Word {
        /// Lower case, with no accents and no 's.
        let text: String
        let capital: Bool
        let possessive: Bool
        let startsSentence: Bool
    }

    private static func split(_ words: String) -> [Word] {
        var found: [Word] = []
        var letters = ""
        var startsSentence = true
        func end() {
            let trimmed = letters.trimmingCharacters(in: CharacterSet(charactersIn: "'-"))
            let possessive = trimmed.lowercased().hasSuffix("'s")
            let word = possessive ? String(trimmed.dropLast(2)) : trimmed
            letters = ""
            guard let first = word.first else { return }
            found.append(
                Word(
                    text: word.folding(
                        options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil),
                    capital: first.isUppercase, possessive: possessive, startsSentence: startsSentence))
            startsSentence = false
        }
        for letter in words {
            if letter.isLetter || letter.isNumber || letter == "-" {
                letters.append(letter)
            } else if letter == "'" || letter == "’" {
                letters.append("'")
            } else {
                end()
                if ".!?:".contains(letter) || letter.isNewline { startsSentence = true }
            }
        }
        end()
        return found
    }

    private static let months: Set<String> = ["april", "may", "june", "august"]
    private static let beforeMonths: Set<String> = [
        "in", "by", "on", "of", "this", "next", "last", "until", "till", "since", "before", "after", "during", "early",
        "mid", "late", "every",
    ]

    /// First names that are also ordinary words. The server has the same list for notes (apps/api/src/rules/note-tags.ts).
    static let everydayWords: Set<String> = months.union([
        "ace", "amber", "an", "angel", "art", "ash", "autumn", "baker", "basil", "bay", "bill", "bliss", "blue", "bob",
        "bud", "buddy", "candy", "case", "cash", "chance", "charity", "chase", "chip", "christian", "clay", "cliff",
        "cooper", "coral", "crystal", "daisy", "dale", "dawn", "dean", "destiny", "do", "drew", "duke", "eve", "faith",
        "fern", "forest", "frank", "gene", "ginger", "glen", "grace", "grant", "guy", "happy", "harmony", "harper",
        "hazel", "heath", "heather", "holly", "honey", "hope", "hunter", "iris", "ivy", "jade", "jay", "jewel", "joy",
        "justice", "king", "kitty", "lane", "lance", "lark", "lily", "long", "love", "major", "mark", "mason", "max",
        "melody", "mercy", "miles", "miller", "misty", "my", "nick", "ocean", "olive", "page", "paris", "parker", "pat",
        "patience", "pearl", "peg", "penny", "pepper", "pierce", "piper", "poppy", "prince", "princess", "rain", "ray",
        "red", "rich", "river", "rob", "robin", "rocky", "rose", "ruby", "sage", "sandy", "scout", "skip", "sky", "so",
        "song", "star", "sue", "summer", "sun", "sunday", "sunny", "taylor", "trinity", "trip", "van", "victor",
        "violet", "wade", "walker", "west", "will", "winter", "wren", "young",
    ])
}

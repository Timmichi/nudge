import Foundation

/// Who a note is about, spotted on the phone as it's typed, so the face shows at once: the server's own rule (`codeTags`
/// in apps/api/src/rules/note-tags.ts), which decides once the note is saved. It also knows the other names you've
/// tagged a friend by ("Pri"), which the phone doesn't have.
enum NoteNames {
    struct Found: Equatable {
        /// The friends named, in the order they were given.
        var friendIds: [String] = []
        /// A first name two friends share, with neither named in full: "Sam?".
        var unsure: [NotePage.Line.Unsure] = []
    }

    static func found(in text: String, friends: [FriendItem]) -> Found {
        let byFirst = Dictionary(grouping: friends) { first($0).lowercased() }
        // A short name that is only a first name two friends share names neither.
        func shared(_ friend: FriendItem) -> Bool {
            let key = first(friend).lowercased()
            return plainName(friend.name).lowercased() == key && (byFirst[key]?.count ?? 0) > 1
        }
        var named = Set(friends.filter { !shared($0) && place(of: $0.name, in: text) != nil }.map(\.id))
        var unsure: [NotePage.Line.Unsure] = []
        var asked: Set<String> = []
        for friend in friends {
            let said = first(friend)
            guard asked.insert(said.lowercased()).inserted, place(of: said, in: text) != nil else { continue }
            let sharing = byFirst[said.lowercased()] ?? []
            if sharing.contains(where: { named.contains($0.id) }) { continue }
            if sharing.count == 1 {
                named.insert(friend.id)
            } else {
                unsure.append(.init(said: said, friendIds: sharing.map(\.id)))
            }
        }
        return Found(friendIds: friends.map(\.id).filter(named.contains), unsure: unsure)
    }

    /// Where the text names the friend: by the name you know them by ("Sam K."), or else by first name. Nil when it doesn't.
    static func place(of friend: FriendItem, in text: String) -> String.Index? {
        place(of: friend.name, in: text) ?? place(of: first(friend), in: text)
    }

    private static func first(_ friend: FriendItem) -> String {
        plainName(friend.firstName).split(separator: " ").first.map(String.init) ?? ""
    }

    /// Names a line needs a capital for: "I will call" isn't Will, and "Priya's mom" isn't your Mom.
    private static let words = NamedFriend.everydayWords.union([
        "jan", "mom", "mum", "mama", "mommy", "mummy", "mother", "dad", "daddy", "papa", "pop", "father", "grandma",
        "grandpa", "granny", "gran", "nan", "nana", "grandad", "aunt", "auntie", "uncle", "cousin", "sis", "sister",
        "bro", "brother", "babe", "baby", "wife", "husband", "coach", "can", "dot", "he", "kit", "min", "norm", "ran",
        "won",
    ])

    /// Where the name is in the text as a whole word, with a capital when it's also an ordinary word. The pieces of
    /// "don't" and "I'm" aren't words, so neither is Don or M. A name with no capitals ("李明") is found inside other
    /// letters too, as Chinese and Japanese have no spaces between words.
    private static func place(of name: String, in text: String) -> String.Index? {
        let plain = plainName(name).trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty else { return nil }
        let caseless = !plain.contains { $0.isUppercase || $0.isLowercase }
        let anyCase = !words.contains(plain.lowercased())
        var from = text.startIndex
        while let found = text.range(of: plain, options: .caseInsensitive, range: from..<text.endIndex) {
            let before = Array(text[..<found.lowerBound].suffix(2))
            let after = Array(text[found.upperBound...].prefix(3))
            let touches = [before.last, after.first].contains { $0.map { $0.isLetter || $0.isNumber } ?? false }
            let endsShortForm = before.count == 2 && before[0].isLetter && "'’".contains(before[1])
            let startsShortForm =
                after.count >= 2 && "'’".contains(after[0]) && "tT".contains(after[1])
                && !(after.count == 3 && after[2].isLetter)
            let whole = !touches && !endsShortForm && !startsShortForm
            if caseless || (whole && (anyCase || text[found.lowerBound].isUppercase)) { return found.lowerBound }
            from = text.index(after: found.lowerBound)
        }
        return nil
    }
}

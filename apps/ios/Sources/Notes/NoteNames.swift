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
        func first(_ friend: FriendItem) -> String {
            plainName(friend.firstName).split(separator: " ").first.map(String.init) ?? ""
        }
        let byFirst = Dictionary(grouping: friends) { first($0).lowercased() }
        // A short name that is only a first name two friends share names neither.
        func shared(_ friend: FriendItem) -> Bool {
            let key = first(friend).lowercased()
            return plainName(friend.name).lowercased() == key && (byFirst[key]?.count ?? 0) > 1
        }
        var named = Set(friends.filter { !shared($0) && says(text, $0.name) }.map(\.id))
        var unsure: [NotePage.Line.Unsure] = []
        var asked: Set<String> = []
        for friend in friends {
            let said = first(friend)
            guard asked.insert(said.lowercased()).inserted, says(text, said) else { continue }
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

    /// The name is in the text as a whole word starting with a capital: "I will call" isn't Will. A name with no
    /// capitals ("李明") is found inside other letters too, as Chinese and Japanese have no spaces between words.
    private static func says(_ text: String, _ name: String) -> Bool {
        let plain = plainName(name).trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty else { return false }
        let caseless = !plain.contains { $0.isUppercase || $0.isLowercase }
        var from = text.startIndex
        while let found = text.range(of: plain, options: .caseInsensitive, range: from..<text.endIndex) {
            let before = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : " "
            let after = found.upperBound < text.endIndex ? text[found.upperBound] : " "
            let whole = ![before, after].contains { $0.isLetter || $0.isNumber }
            if caseless || (whole && text[found.lowerBound].isUppercase) { return true }
            from = text.index(after: found.lowerBound)
        }
        return false
    }
}

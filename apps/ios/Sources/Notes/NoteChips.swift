import NudgeUI

/// A note's lines in the words of NudgeUI's chips: who they're about, and their dates. The list and a note's own page
/// draw the same ones.
@MainActor struct NoteChips {
    let friends: FriendsStore
    let photos: ContactPhotos

    func person(_ friend: FriendItem) -> Bubble.Person {
        Bubble.Person(name: friend.name, shortName: friend.name, photo: photos.photo(for: friend.contactId))
    }

    /// A friend's chip with no pip ring, or nil when the friends list doesn't have them.
    func friend(_ id: String) -> NoteTag? {
        friends.all.first { $0.id == id }.map { NoteTag(id: id, .friend(person($0), pips: nil)) }
    }

    /// What each line shows under it on the note's own page.
    func rows(_ lines: [NotePage.Line]) -> [NoteLineChips] {
        lines.map { line in
            let tags = tags([line], asksWho: true)
            let who = tags.contains { if case .who = $0.kind { true } else { false } }
            let people = tags.filter { if case .friend = $0.kind { true } else { false } }.count
            // Split into lines: more than one sentence, with a "Who?" or more than 2 people (spec 015, item 8).
            let split = (who || people > 2) && NotePageStore.sentences(line.text).count > 1
            return NoteLineChips(id: line.id, tags: tags, dates: dates([line]), offersSplit: split)
        }
    }

    /// Each friend once, in the order the lines name them, then Me, then each "Sam?".
    /// - Parameter asksWho: "Who?" ("she") too, on the note's own page.
    func tags(_ lines: [NotePage.Line], asksWho: Bool = false) -> [NoteTag] {
        var seen: Set<String> = []
        var tags = lines.flatMap(\.tags).filter { seen.insert($0.friendId).inserted }.compactMap { friend($0.friendId) }
        if lines.contains(where: { $0.me != nil }) { tags.append(NoteTag(id: "me", .me)) }
        let offered = offered(lines)
        for said in lines.flatMap(\.unsure).map(\.said) where seen.insert(NotePage.Line.unsureTag(said)).inserted {
            let choices = (offered[said] ?? []).map(person)
            let named = Self.isName(said, of: choices.map(\.name))
            guard named || asksWho else { continue }
            tags.append(
                NoteTag(
                    id: NotePage.Line.unsureTag(said),
                    named ? .unsure(said: said, choices: choices) : .who(said: said, choices: choices)))
        }
        return tags
    }

    /// Each "Sam?" or "Who?"'s friends, by its words: the ones in the friends list, in the server's order.
    func offered(_ lines: [NotePage.Line]) -> [String: [FriendItem]] {
        Dictionary(
            lines.flatMap(\.unsure).map { unsure in
                (unsure.said, unsure.friendIds.compactMap { id in friends.all.first { $0.id == id } })
            },
            uniquingKeysWith: { first, _ in first })
    }

    /// Two friends whose names start with the word ("Sam" for Sam Kim and Sam Ortiz) is "Sam?"; any other word ("she",
    /// "her sister"), even one a name starts with ("he" for Henry), is "Who?".
    static func isName(_ said: String, of names: [String]) -> Bool {
        let word = said.lowercased()
        guard !names.isEmpty, let first = word.split(separator: " ").first, !pronouns.contains(String(first)) else {
            return false
        }
        return names.allSatisfy { $0.lowercased().hasPrefix(word) }
    }

    private static let pronouns: Set<String> = ["he", "she", "they", "him", "her", "them", "his", "hers", "their"]

    /// Each date once, at most `most`: a long note can have dozens.
    func dates(_ lines: [NotePage.Line], most: Int = 3) -> [NoteDate] {
        var seen: Set<String> = []
        return Array(
            lines.flatMap { line in
                line.dates.sorted { $0.place < $1.place }.map { date in
                    NoteDate(shown: date.shown, reading: date.reading(writtenOn: line.writtenOn), sure: date.sure)
                }
            }.filter { seen.insert($0.shown).inserted }.prefix(most))
    }
}

/// Who one line is about and its dates, for the row under it.
struct NoteLineChips {
    /// The line's id.
    let id: String
    let tags: [NoteTag]
    let dates: [NoteDate]
    let offersSplit: Bool

    /// The same only while the row would be drawn the same, so typing redraws no other line's.
    var look: String {
        func look(_ person: Bubble.Person) -> String {
            "\(person.name)/\(person.shortName ?? "")/\(person.photo != nil)"
        }
        let who = tags.map { tag in
            switch tag.kind {
            case .friend(let person, _): "\(tag.id) \(look(person))"
            case .me: tag.id
            case .unsure(_, let choices), .who(_, let choices): "\(tag.id) \(choices.map(look))"
            }
        }
        return "\(who) \(dates.map { "\($0.shown) \($0.reading) \($0.sure)" }) \(offersSplit)"
    }
}

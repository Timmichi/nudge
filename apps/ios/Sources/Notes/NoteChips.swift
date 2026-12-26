import NudgeUI

/// A note's lines in the words of NudgeUI's chips: who they're about, and their dates. The list and a note's own page
/// draw the same ones.
@MainActor struct NoteChips {
    let friends: FriendsStore
    let photos: ContactPhotos

    func person(_ friend: FriendItem) -> Bubble.Person {
        Bubble.Person(name: friend.name, shortName: friend.name, photo: photos.photo(for: friend.contactId))
    }

    /// What each line shows under it on the note's own page.
    func rows(_ lines: [NotePage.Line]) -> [NoteLineChips] {
        lines.map { line in
            let tags = tags([line], asksWho: true)
            let who = tags.contains { tag in
                switch tag.kind {
                case .who, .whoNoGuess: true
                case .friend, .me, .unsure: false
                }
            }
            let people = tags.filter { if case .me = $0.kind { false } else { true } }.count
            // Split into lines, only when it's unclear who a sentence is about: more than one sentence, a "Who?", and
            // someone else on the line too (spec 015, item 8).
            let split = who && people > 1 && NotePageStore.sentences(line.text).count > 1
            return NoteLineChips(id: line.id, tags: tags, dates: dates([line]), offersSplit: split)
        }
    }

    /// Each friend once, in the order the lines name them, then Me, then each "Sam?".
    /// - Parameter asksWho: "Who?" ("she") too, on the note's own page.
    func tags(_ lines: [NotePage.Line], asksWho: Bool = false) -> [NoteTag] {
        var seen: Set<String> = []
        var tags = lines.flatMap(named).filter { seen.insert($0.id).inserted }
            .map { NoteTag(id: $0.id, .friend(person($0), pips: nil)) }
        if lines.contains(where: { $0.me != nil }) { tags.append(NoteTag(id: "me", .me)) }
        let offered = offered(lines)
        for unsure in lines.flatMap(\.unsure) where seen.insert(NotePage.Line.unsureTag(unsure.said)).inserted {
            let said = unsure.said
            // No guess from the server. Guesses the friends list doesn't have yet keep their menu.
            if unsure.friendIds.isEmpty {
                if asksWho { tags.append(NoteTag(id: NotePage.Line.unsureTag(said), .whoNoGuess(said: said))) }
                continue
            }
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

    /// The friends a line is about, in the order its words name them, both while you type and once it's saved. One the words
    /// don't name (picked by hand, "she") comes after those, in the server's order.
    private func named(_ line: NotePage.Line) -> [FriendItem] {
        let tagged = line.tags.compactMap { tag in friends.all.first { $0.id == tag.friendId } }
        guard tagged.count > 1 else { return tagged }
        let places = tagged.map { NoteNames.place(of: $0, in: line.text) ?? line.text.endIndex }
        return zip(tagged, places).enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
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

    /// Words from the start of a line, inside a title: "He" is "he". Others stay as typed, since they may be a name.
    nonisolated static func midSentence(_ said: String) -> String {
        guard let first = said.split(separator: " ").first?.lowercased(), pronouns.contains(first) else { return said }
        return first + said.dropFirst(first.count)
    }

    nonisolated private static let pronouns: Set<String> = [
        "he", "she", "they", "him", "her", "them", "his", "hers", "their",
    ]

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
            case .me, .whoNoGuess: tag.id
            case .unsure(_, let choices), .who(_, let choices): "\(tag.id) \(choices.map(look))"
            }
        }
        return "\(who) \(dates.map { "\($0.shown) \($0.reading) \($0.sure)" }) \(offersSplit)"
    }
}

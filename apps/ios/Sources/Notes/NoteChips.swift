import NudgeUI

/// A note's lines in the words of NudgeUI's chips: who they're about, and their dates. The box, the list and a note's
/// own screen draw the same ones.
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

    /// Each friend once, in the order the lines name them, then Me, then each "Sam?".
    /// - Parameter asksWho: "Who?" ("she") too, on the note's own screen.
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

/// What Nudge spots in the words in the box as they're typed.
struct NoteSpotted: Equatable {
    var names = NoteNames.Found()
    var dates: [NotePage.Line.LineDate] = []

    init() {}

    init(_ text: String, friends: [FriendItem], today: String) {
        names = NoteNames.found(in: text, friends: friends)
        var seen: Set<String> = []
        dates = text.split(whereSeparator: \.isNewline)
            .flatMap { NoteDates.found(in: String($0), writtenOn: today) }
            .filter { seen.insert($0.shown).inserted }
    }

    /// The words as a line, for `NoteChips`. With a face picked, the note is about them whether it names them or not.
    func line(about friend: String?) -> NotePage.Line {
        let named = names.friendIds.filter { $0 != friend }
        return NotePage.Line(
            id: "", text: "", writtenOn: NudgeDay.of(.now),
            tags: ([friend].compactMap { $0 } + named).map { .init(friendId: $0, state: "auto") }, unsure: names.unsure,
            me: nil, dates: dates.enumerated().map { $1.at($0 + 1) })
    }
}

extension NotePage.Line.LineDate {
    /// The same date in another place on the line.
    fileprivate func at(_ place: Int) -> Self { Self(place: place, on: on, until: until, span: span, sure: sure) }
}

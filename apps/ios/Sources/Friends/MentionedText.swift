import Foundation

/// Words you're writing, and the friends you picked in them with @ (specs/015-notes, "Picking a friend with @"). The same
/// rules for the chat, a note and search; no screen in here. Places are counted in UTF-16, as the text fields count them.
struct MentionedText: Equatable, Codable {
    /// A friend's name in the words, put there by a pick.
    struct Mark: Equatable, Codable {
        let friendId: String
        var start: Int
        let length: Int
        var end: Int { start + length }
        var range: NSRange { NSRange(location: start, length: length) }

        func moved(by places: Int) -> Mark { Mark(friendId: friendId, start: start + places, length: length) }
    }

    /// The @ before the cursor and what you typed after it.
    struct Asked: Equatable {
        let range: NSRange
        /// "sam o" in "Dinner with @sam o"; empty right after the @.
        let typed: String
    }

    private(set) var text = ""
    /// In the order they stand in the words, never overlapping.
    private(set) var marks: [Mark] = []

    /// After the last word.
    var end: NSRange { NSRange(location: (text as NSString).length, length: 0) }

    /// The friends picked, in the order they stand in the words, each one once.
    var friendIds: [String] {
        marks.map(\.friendId).reduce(into: []) { ids, id in if !ids.contains(id) { ids.append(id) } }
    }

    /// The @ word the cursor is in, or nil when the list has nothing to open for. An @ after a letter, a digit or one of
    /// . _ % + - is part of an email address.
    func asked(at cursor: Int) -> Asked? {
        let all = text as NSString
        guard cursor <= all.length else { return nil }
        let at = all.range(of: "@", options: .backwards, range: NSRange(location: 0, length: cursor))
        guard at.location != NSNotFound else { return nil }
        if let before = all.substring(to: at.location).last,
            before.isLetter || before.isNumber || "._%+-".contains(before)
        {
            return nil
        }
        let range = NSRange(location: at.location, length: cursor - at.location)
        guard !marks.contains(where: { $0.start < cursor && $0.end > at.location }) else { return nil }
        let typed = all.substring(with: NSRange(location: at.location + 1, length: range.length - 1))
        guard typed.first?.isWhitespace != true, !typed.contains(where: \.isNewline) else { return nil }
        return Asked(range: range, typed: typed)
    }

    /// Puts the friend's name and a space where the @ and the letters after it were, and marks the name. Returns where
    /// the cursor goes: after the space. Nil, and nothing changes, when the words are no longer the ones `asked` is from.
    mutating func pick(_ friend: FriendItem, for asked: Asked, among friends: [FriendItem]) -> Int? {
        guard self.asked(at: NSMaxRange(asked.range)) == asked else { return nil }
        let name = plainName(Self.shown(friend, among: friends))
        let length = (name as NSString).length
        // A space that's already there does ("@sa and Priya", picked with the cursor after "sa").
        let after = (text as NSString).substring(from: NSMaxRange(asked.range))
        put(name + (after.first == " " ? "" : " "), in: asked.range)
        marks.append(Mark(friendId: friend.id, start: asked.range.location, length: length))
        marks.sort { $0.start < $1.start }
        return asked.range.location + length + 1
    }

    /// The words changed under your fingers, from `text` to `new`. Letters taken out of a marked name take the whole name;
    /// letters put inside one take its mark off and leave the words. Returns where the cursor goes when a whole name
    /// went, else nil: the text field has it right.
    /// - Parameter selected: what was selected before the change. It tells typing "S" over "Sam Lee" from deleting "am Lee".
    mutating func type(_ new: String, over selected: NSRange? = nil) -> Int? {
        let change = Change(from: text, to: new, over: selected, around: marks)
        let touched = marks.filter { change.touches($0) }
        marks.removeAll(where: touched.contains)
        guard change.added == 0, !touched.isEmpty else {
            text = new
            moveMarks(after: change.removed, by: change.added - change.removed.length)
            return nil
        }
        let gone = touched.reduce(change.removed) { NSUnionRange($0, $1.range) }
        put("", in: gone)
        return gone.location
    }

    /// Swaps part of the words, and moves the marks after it. None may be inside.
    private mutating func put(_ words: String, in range: NSRange) {
        text = (text as NSString).replacingCharacters(in: range, with: words)
        moveMarks(after: range, by: (words as NSString).length - range.length)
    }

    private mutating func moveMarks(after range: NSRange, by places: Int) {
        for i in marks.indices where marks[i].start >= NSMaxRange(range) { marks[i].start += places }
    }

    /// The one stretch where two versions of the words differ.
    private struct Change {
        let removed: NSRange
        /// How many letters came in its place.
        let added: Int

        /// The same change can often be read in several places ("ee" losing an "e"). The one that takes the least of the
        /// marked names with it counts: none, or a whole name rather than the end of it and the start of the next word.
        init(from old: String, to new: String, over selected: NSRange?, around marks: [Mark]) {
            let (was, now) = (Array(old.utf16), Array(new.utf16))
            if let selected, selected.length > 0, NSMaxRange(selected) <= was.count,
                now.count >= was.count - selected.length, was[..<selected.location] == now[..<selected.location],
                was[NSMaxRange(selected)...].elementsEqual(now.suffix(was.count - NSMaxRange(selected)))
            {
                self.init(removed: selected, added: now.count - was.count + selected.length)
                return
            }
            let most = min(was.count, now.count)
            var same = 0
            while same < most, was[same] == now[same] { same += 1 }
            var after = 0
            while after < most - same, was[was.count - 1 - after] == now[now.count - 1 - after] { after += 1 }
            var readings: [Change] = []
            while true {
                readings.append(
                    Change(
                        removed: NSRange(location: same, length: was.count - after - same),
                        added: now.count - after - same))
                // One letter earlier, while the letter before the change is also its last one.
                guard same > 0, was[same - 1] == was[was.count - 1 - after], now[same - 1] == now[now.count - 1 - after]
                else { break }
                same -= 1
                after += 1
            }
            self = readings.min { $0.extra(marks) < $1.extra(marks) } ?? readings[0]
        }

        private init(removed: NSRange, added: Int) {
            self.removed = removed
            self.added = added
        }

        /// How many letters of the names it touches go beyond the change itself.
        private func extra(_ marks: [Mark]) -> Int {
            let touched = marks.filter { touches($0) }
            return touched.reduce(removed) { NSUnionRange($0, $1.range) }.length - removed.length
        }

        /// Whether it takes letters out of the name, or puts some between them. Right before or after it doesn't count.
        func touches(_ mark: Mark) -> Bool {
            if removed.length == 0 { return mark.start < removed.location && removed.location < mark.end }
            return mark.start < NSMaxRange(removed) && removed.location < mark.end
        }
    }
}

/// Words with their picks, taken out of the box and put back in it.
extension MentionedText {
    /// Without the spaces and empty lines around them.
    var trimmed: MentionedText {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = (text as NSString).range(of: words).location
        return MentionedText(text: words, marks: marks.map { $0.moved(by: -before) })
    }

    /// Other words all at once, as the mic and a suggestion write them; the names still in them stay picked. The mic takes
    /// out the spaces around the old words as it adds to them, so those go first: a change at both ends reads as new words.
    mutating func rewrite(_ new: String) {
        self = trimmed
        _ = type(new)
    }

    /// These words, and `next` on the line under them. Only the first `most` friends stay picked.
    func followed(by next: MentionedText, atMost most: Int) -> MentionedText {
        guard !text.isEmpty else { return next }
        guard !next.text.isEmpty else { return self }
        let start = (text as NSString).length + 1
        var both = MentionedText(
            text: text + "\n" + next.text, marks: marks + next.marks.map { $0.moved(by: start) })
        let kept = both.friendIds.prefix(most)
        both.marks.removeAll { !kept.contains($0.friendId) }
        return both
    }
}

/// The friends the list on @ shows, and what it calls them.
extension MentionedText {
    /// "Noah", or "Sam Lee" when two of your friends are called Sam. As saved, emoji and all.
    static func shown(_ friend: FriendItem, among friends: [FriendItem]) -> String {
        let first = folded(plainName(friend.firstName))
        let shared = friends.contains { $0.id != friend.id && folded(plainName($0.firstName)) == first }
        return shared
            ? [friend.firstName, friend.lastName].compactMap(\.self).joined(separator: " ") : friend.firstName
    }

    /// The friends whose first or last name starts with what you typed after the @, in the order given; all of them for
    /// nothing typed. "sam o" is Sam Ortiz. Capitals and accents don't matter.
    static func matching(_ typed: String, among friends: [FriendItem]) -> [FriendItem] {
        let typed = folded(typed)
        return friends.filter { friend in
            let last = friend.lastName.map { folded(plainName($0)) }
            let whole = [folded(plainName(friend.firstName)), last].compactMap(\.self).joined(separator: " ")
            return whole.hasPrefix(typed) || last?.hasPrefix(typed) == true
        }
    }

    /// A name for matching. The keyboard types ’ in "O’Brien"; Contacts may have '.
    private static func folded(_ name: String) -> String {
        name.replacingOccurrences(of: "’", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

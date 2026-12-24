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
    /// the cursor goes: after the space.
    mutating func pick(_ friend: FriendItem, for asked: Asked, among friends: [FriendItem]) -> Int {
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
    mutating func type(_ new: String) -> Int? {
        let change = Change(from: text, to: new, around: marks)
        let touched = marks.filter { change.touches($0) }
        guard change.added == 0, let first = touched.first, let last = touched.last else {
            marks.removeAll(where: touched.contains)
            text = new
            moveMarks(after: change.removed, by: change.added - change.removed.length)
            return nil
        }
        marks.removeAll(where: touched.contains)
        let start = min(first.start, change.removed.location)
        let end = max(last.end, NSMaxRange(change.removed))
        put("", in: NSRange(location: start, length: end - start))
        return start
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

        /// The same change can often be read in several places ("ee" losing an "e"): the one that touches no mark counts.
        init(from old: String, to new: String, around marks: [Mark]) {
            let (was, now) = (Array(old.utf16), Array(new.utf16))
            let most = min(was.count, now.count)
            var same = 0
            while same < most, was[same] == now[same] { same += 1 }
            var after = 0
            while after < most - same, was[was.count - 1 - after] == now[now.count - 1 - after] { after += 1 }
            func change(_ same: Int, _ after: Int) -> Change {
                Change(
                    removed: NSRange(location: same, length: was.count - after - same),
                    added: now.count - after - same)
            }
            let latest = change(same, after)
            var reading = latest
            // One letter earlier each time, while the letter before the change is also its last one.
            while marks.contains(where: { reading.touches($0) }) {
                guard same > 0, was[same - 1] == was[was.count - 1 - after], now[same - 1] == now[now.count - 1 - after]
                else {
                    reading = latest
                    break
                }
                same -= 1
                after += 1
                reading = change(same, after)
            }
            self = reading
        }

        private init(removed: NSRange, added: Int) {
            self.removed = removed
            self.added = added
        }

        /// Whether it takes letters out of the name, or puts some between them. Right before or after it doesn't count.
        func touches(_ mark: Mark) -> Bool {
            if removed.length == 0 { return mark.start < removed.location && removed.location < mark.end }
            return mark.start < NSMaxRange(removed) && removed.location < mark.end
        }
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

import Foundation
import Testing

@testable import Nudge

/// Picking a friend with @, the rules with no screen (specs/015-notes, "Picking a friend with @").
struct MentionedTextTests {
    private static func friend(_ first: String, _ last: String? = nil) -> FriendItem {
        FriendItem(
            id: [first, last].compactMap(\.self).joined(separator: " "), name: first, firstName: first, middleName: nil,
            lastName: last, contactId: nil, rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }
    private static let friends = [
        friend("Noah", "Carter"), friend("Mom ❤️"), friend("Sam", "Lee"), friend("José"), friend("Sam", "Ortiz"),
        friend("Mia", "O'Brien"),
    ]

    /// Types `words` a letter at a time, as the keyboard does.
    private static func typing(_ words: String, in text: MentionedText = MentionedText()) -> MentionedText {
        words.reduce(into: text) { text, letter in _ = text.type(text.text + String(letter)) }
    }

    /// Types `words`, which end in an @ word, and picks the friend.
    private static func picking(_ id: String, after words: String, in text: MentionedText = MentionedText()) throws
        -> MentionedText
    {
        var text = typing(words, in: text)
        let asked = try #require(text.asked(at: text.text.utf16.count))
        _ = text.pick(try #require(friends.first { $0.id == id }), for: asked, among: friends)
        return text
    }

    private static func marked(_ text: MentionedText) -> [String] {
        text.marks.map { (text.text as NSString).substring(with: $0.range) }
    }

    // MARK: Which @ counts

    /// Break: the list not opening at the start, after a space or after "(", or narrowing by the wrong letters.
    @Test(arguments: [
        ("@", ""), ("Dinner with @sa", "sa"), ("Dinner (@sam o", "sam o"), ("Hi\n@no", "no"), ("me@home.com @m", "m"),
        ("🏀 @sa", "sa"), ("@sam and @", ""),
    ])
    func opens(words: String, typed: String) {
        #expect(Self.typing(words).asked(at: words.utf16.count)?.typed == typed)
    }

    /// Break: the list opening in the middle of an email address, for an @ standing alone, or on the line below.
    @Test(arguments: [
        "", "sam", "sam@", "sam@home", "a.b_@x", "9@x", "c++@x", "50%@x", "a-@x", "@ ", "@ sam", "@sam\n",
    ])
    func staysClosed(_ words: String) {
        #expect(Self.typing(words).asked(at: words.utf16.count) == nil)
    }

    /// Break: the letters after the cursor counted too, or an @ after it.
    @Test func onlyBeforeTheCursor() {
        let text = Self.typing("Call @sam @no")
        #expect(text.asked(at: 7) == .init(range: NSRange(location: 5, length: 2), typed: "s"))
        #expect(text.asked(at: 5) == nil)
        #expect(text.asked(at: 99) == nil)
    }

    /// Break: an @ put in front of a marked name opens the list, and a pick then writes over that name.
    @Test func neverOverAMarkedName() throws {
        var text = try Self.picking("Sam Lee", after: "@sa")
        _ = text.type("@Sam Lee ")
        #expect(text.asked(at: 8) == nil)
        #expect(text.asked(at: 1)?.typed == "")
    }

    // MARK: Who the list shows

    /// Break: a friend missed because of capitals, an accent, the keyboard's ’ or an emoji; found by the middle of a
    /// name; the order changed; or the list still open for a name that's over.
    @Test(arguments: [
        ("", ["Noah Carter", "Mom ❤️", "Sam Lee", "José", "Sam Ortiz", "Mia O'Brien"]),
        ("SA", ["Sam Lee", "Sam Ortiz"]),
        ("sam o", ["Sam Ortiz"]), ("lee", ["Sam Lee"]), ("car", ["Noah Carter"]), ("jose", ["José"]),
        ("mom", ["Mom ❤️"]),
        ("o’b", ["Mia O'Brien"]), ("am", []), ("sam x", []), ("mom ", []),
    ])
    func narrows(typed: String, ids: [String]) {
        #expect(MentionedText.matching(typed, among: Self.friends).map(\.id) == ids)
    }

    /// Break: two Sams that look the same, also once only one is left in the list; or a last name nobody needs.
    @Test func lastNamesOnlyForSharedFirstNames() {
        let shown = Self.friends.map { MentionedText.shown($0, among: Self.friends) }
        #expect(shown == ["Noah", "Mom ❤️", "Sam Lee", "José", "Sam Ortiz", "Mia"])
        let same = [Self.friend("Sam"), Self.friend("sam ❤️", "Kim")]
        #expect(same.map { MentionedText.shown($0, among: same) } == ["Sam", "sam ❤️ Kim"])
    }

    // MARK: A pick

    /// Break: the @ left in the words, no space to type on from, an emoji in a sentence, or the cursor in the wrong place.
    @Test func putsInTheNameAndASpace() throws {
        let sam = try Self.picking("Sam Lee", after: "Dinner with @sa")
        #expect(sam.text == "Dinner with Sam Lee ")
        #expect(Self.marked(sam) == ["Sam Lee"])
        let mom = try Self.picking("Mom ❤️", after: "and @", in: sam)
        #expect(mom.text == "Dinner with Sam Lee and Mom ")
        #expect(Self.marked(mom) == ["Sam Lee", "Mom"])
    }

    /// Break: a pick in the middle leaves two spaces, or moves the marks after it off their names.
    @Test func picksInTheMiddle() throws {
        var text = try Self.picking("Noah Carter", after: "🏀 with and @no")
        _ = text.type("🏀 with @sa and Noah ")
        let asked = try #require(text.asked(at: 11))
        let cursor = text.pick(Self.friends[2], for: asked, among: Self.friends)
        #expect(text.text == "🏀 with Sam Lee and Noah ")
        #expect(cursor == 16)
        #expect(Self.marked(text) == ["Sam Lee", "Noah"])
        #expect(text.friendIds == ["Sam Lee", "Noah Carter"])
    }

    /// Break: the words changed between the list opening and the tap, and the pick writes over others or crashes.
    @Test(arguments: ["Dinner with ", "", "Dinner with Noah", "Dinner with @no"])
    func neverOverWordsThatChanged(_ now: String) throws {
        var text = Self.typing("Dinner with @sa")
        let asked = try #require(text.asked(at: 15))
        _ = text.type(now)
        let cursor = text.pick(Self.friends[2], for: asked, among: Self.friends)
        #expect(cursor == nil)
        #expect(text.text == now)
        #expect(text.friendIds.isEmpty)
    }

    /// Break: a friend picked twice sent twice.
    @Test func eachFriendOnce() throws {
        let twice = try Self.picking("Sam Lee", after: "or @sa", in: Self.picking("Sam Lee", after: "@sa"))
        #expect(twice.marks.count == 2)
        #expect(twice.friendIds == ["Sam Lee"])
    }

    // MARK: Changing the words

    /// Break: Backspace at the end of the name, or inside it, or a selection over part of it, leaves half a name.
    @Test(arguments: [
        "Dinner with Sam Le tonight", "Dinner with Sm Lee tonight", "Dinner with  tonight", "Dinner with Sam",
    ])
    func takesTheWholeName(_ left: String) throws {
        var text = Self.typing("tonight", in: try Self.picking("Sam Lee", after: "Dinner with @sa"))
        let cursor = text.type(left)
        #expect(text.text == (left.hasSuffix("tonight") ? "Dinner with  tonight" : "Dinner with "))
        #expect(cursor == 12)
        #expect(text.marks.isEmpty)
    }

    /// Break: one Backspace takes two names, or a selection over two leaves one.
    @Test func takesOnlyTheNamesItTouches() throws {
        let both = try Self.picking("Noah Carter", after: "@no", in: Self.picking("Sam Lee", after: "@sa"))
        var one = both
        _ = one.type("Sam Lee Noa ")
        #expect(one.text == "Sam Lee  ")
        #expect(one.friendIds == ["Sam Lee"])
        var none = both
        _ = none.type("Sam ah ")
        #expect(none.text == " ")
        #expect(none.friendIds.isEmpty)
    }

    /// Break: a name deleted with the space beside it takes letters, or another friend, from the words after it that start
    /// the same way.
    @Test func leavesTheNextWord() throws {
        var sunday = Self.typing("Sunday", in: try Self.picking("Sam Lee", after: "Dinner with @sa"))
        _ = sunday.type("Dinner with Sunday")
        #expect(sunday.text == "Dinner with Sunday")
        #expect(sunday.marks.isEmpty)
        var sams = try Self.picking("Sam Ortiz", after: "@sam o", in: Self.picking("Sam Lee", after: "@sa"))
        _ = sams.type("Sam Ortiz ")
        #expect(sams.text == "Sam Ortiz ")
        #expect(sams.friendIds == ["Sam Ortiz"])
    }

    /// Break: typing over a selected name loses the letter you typed when the name starts or ends with it.
    @Test(arguments: [("Dinner with S ", 12, 7), ("Dinner with Sam L ", 16, 3), ("Dinner with e ", 12, 7)])
    func keepsWhatYouTypedOverAName(_ words: String, from: Int, length: Int) throws {
        var text = try Self.picking("Sam Lee", after: "Dinner with @sa")
        #expect(text.type(words, over: NSRange(location: from, length: length)) == nil)
        #expect(text.text == words)
        #expect(text.marks.isEmpty)
    }

    /// Break: a selection from before another change (autocorrect, dictation) read as this one's.
    @Test func aSelectionThatDoesNotFitIsLeftOut() throws {
        var text = try Self.picking("Sam Lee", after: "Dinner with @sa")
        _ = text.type("Lunch with Sam Lee ", over: NSRange(location: 12, length: 7))
        #expect(Self.marked(text) == ["Sam Lee"])
        _ = text.type("", over: NSRange(location: 40, length: 7))
        #expect(text == MentionedText())
    }

    /// Break: a changed name still sends the friend, or the words you typed are lost.
    @Test(arguments: ["Dinner with Sam Leo ", "Dinner with Samm Lee ", "Dinner with Pat"])
    func aChangedNameIsPlainWords(_ words: String) throws {
        var text = try Self.picking("Sam Lee", after: "Dinner with @sa")
        #expect(text.type(words) == nil)
        #expect(text.text == words)
        #expect(text.marks.isEmpty)
    }

    /// Break: words changed anywhere else, right beside the name too, take the mark off or move it off the name.
    @Test(arguments: [
        "Lunch with Sam Lee ", "Dinner with SSam Lee ", "Dinner with Sam Leee ", "Dinner with Sam Lee's ", "Sam Lee ",
        "Dinner with Sam Lee", "🏀🏈 Dinner with Sam Lee ",
    ])
    func keepsTheMark(_ words: String) throws {
        var text = try Self.picking("Sam Lee", after: "Dinner with @sa")
        #expect(text.type(words) == nil)
        #expect(text.text == words)
        #expect(Self.marked(text) == ["Sam Lee"])
    }

    /// Break: an emoji swapped for one that shares half of it breaks the words.
    @Test func emojiStayWhole() throws {
        var text = try Self.picking("Sam Lee", after: "😀 @sa")
        _ = text.type("😁 Sam Lee ")
        #expect(text.text == "😁 Sam Lee ")
        #expect(Self.marked(text) == ["Sam Lee"])
    }
}

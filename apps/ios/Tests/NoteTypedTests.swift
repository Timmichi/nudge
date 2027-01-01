import Foundation
import Testing

@testable import Nudge

/// A note typed as one text (spec 015, "One running list"): which line each word belongs to, and the names and dates
/// that show for words the server hasn't read yet.
@MainActor struct NoteTypedTests {
    private static let friends = [
        friend("priya", "Priya"), friend("noah", "Noah"), friend("sam-kim", "Sam K.", "Sam"),
        friend("sam-ortiz", "Sam O.", "Sam"),
    ]

    private static func friend(_ id: String, _ name: String, _ firstName: String? = nil) -> FriendItem {
        FriendItem(
            id: id, name: name, firstName: firstName ?? name, middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }

    /// A line as the server last answered it, written on Monday, Dec 21.
    private static func line(_ text: String, tags: [(String, String)] = []) -> NotePage.Line {
        NotePage.Line(
            id: "a", text: text, writtenOn: "2026-12-21", tags: tags.map { .init(friendId: $0.0, state: $0.1) },
            unsure: [], me: nil, dates: [])
    }

    private static func rows(_ texts: [String]) -> [NotePageStore.Typed] {
        texts.enumerated().map { .init(id: "\($0)", text: $1) }
    }

    // Break: the first time's examples naming made-up people when you have friends, a made-up name you know someone by
    // showing twice, or an emoji in the middle of a sentence.
    @Test func examplesAreAboutYourOwnFriends() {
        let all = NoteListView.examples(Self.friends)
        #expect(all.map(\.friend?.id) == ["priya", "noah", "sam-kim"])
        #expect(all.last?.words == "Sam K. wants to see the sea lions at Pier 39")
        let one = NoteListView.examples([Self.friend("noah", "Noah ❤️")])
        #expect(one.map(\.friend?.id) == ["noah", nil, nil])
        #expect(one.map { $0.words.prefix { $0 != " " } } == ["Noah", "Priya", "Mom"])
        #expect(NoteListView.examples([]).count == 3)
    }

    // Break: names and dates in new words waiting for the server, so nothing shows while you type.
    @Test func newWordsShowTheirNamesAndDates() {
        let typed = Self.line("").typed("Noah has an interview tomorrow", friends: Self.friends)
        #expect(typed.tags == [.init(friendId: "noah", state: "auto")])
        #expect(typed.dates.map(\.shown) == ["Tue, Dec 22"])
        #expect(Self.line("").typed("Sam called", friends: Self.friends).unsure.map(\.said) == ["Sam"])
    }

    // Break: a new note's names showing only once it has saved.
    @Test func aNewNoteShowsItsNamesBeforeItSaves() {
        let page = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
                accessToken: { realToken }),
            note: Note(id: "n", day: "2026-12-21", version: nil, lines: []), friends: { Self.friends },
            clock: ManualClock())
        page.type("Noah called")
        #expect(page.typedLines.first?.tags.map(\.friendId) == ["noah"])
    }

    // Break: the next letter typed bringing back a name taken off by hand, or dropping one added by hand.
    @Test func changesByHandStayAsYouType() {
        let removed = Self.line("Noah called").typed("Noah called Priya", friends: Self.friends)
        #expect(removed.tags.map(\.friendId) == ["priya"])
        let added = Self.line("She called", tags: [("priya", "you")]).typed("She called again", friends: Self.friends)
        #expect(added.tags == [.init(friendId: "priya", state: "you")])
        // "Sam?" answered with Sam K. isn't asked again.
        let answered = Self.line("Sam called", tags: [("sam-kim", "you")]).typed("Sam called!", friends: Self.friends)
        #expect(answered.unsure.isEmpty)
        #expect(answered.tags.map(\.friendId) == ["sam-kim"])
    }

    // Break: a line under the one being changed getting a new id, so it loses its tags and dates.
    @Test func linesAroundAChangeKeepTheirIds() {
        let ids = { (text: String, texts: [String]) in NoteText.lines(text, from: Self.rows(texts)).map(\.id) }
        #expect(ids("one\ntwo!\nthree", ["one", "two", "three"]) == ["0", "1", "2"])
        #expect(ids("one\nthree", ["one", "two", "three"]) == ["0", "2"])
        #expect(ids("one\nthree!", ["one", "three!"]) == ["0", "1"])
        let split = ids("one\ntw\no\nthree", ["one", "two", "three"])
        #expect(split.count == 4)
        #expect([split[0], split[1], split[3]] == ["0", "1", "2"])
        #expect(ids("", ["one", "two"]) == ["0"])
    }
}

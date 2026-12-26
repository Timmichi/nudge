import Foundation
import Testing

@testable import Nudge

/// When the list on @ opens (specs/015-notes and specs/010-nudge-agent, "Picking a friend with @").
struct MentionPickerTests {
    private static func friend(_ last: String) -> FriendItem {
        FriendItem(
            id: "Sam \(last)", name: "Sam", firstName: "Sam", middleName: nil, lastName: last, contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }

    private let friends = [friend("Lee"), friend("Ortiz")]

    /// Break: a 21st friend picked in one message. The server refuses it, and the message goes again with no picks at all.
    @Test func noOneIsListedAfter20Picks() throws {
        #expect(ChatCalls.friendsPicked == 20)
        let many = (1...21).map { Self.friend("\($0)") }
        var words = MentionedText()
        for (index, friend) in many.enumerated() {
            _ = words.type(words.text + "@")
            let end = NSRange(location: words.text.utf16.count, length: 0)
            let listed = words.listed(at: end, among: many, atMost: ChatCalls.friendsPicked)
            guard index < 20 else { return #expect(listed == nil) }
            _ = words.pick(friend, for: try #require(listed).asked, among: many)
        }
    }

    /// Break: what you type after tapping a suggestion going in front of it.
    @MainActor @Test func aSuggestionLeavesTheCursorAfterIt() {
        let chrome = ChromeState()
        chrome.draft = "Dinner with Priya on Friday"
        #expect(chrome.cursor == NSRange(location: 27, length: 0))
    }

    /// Break: the list opening with words selected, or with nobody in it.
    @Test func whoIsListed() {
        var words = MentionedText()
        _ = words.type("Dinner with @sa")
        let end = NSRange(location: 15, length: 0)
        #expect(words.listed(at: end, among: friends, atMost: 20)?.friends == friends)
        #expect(words.listed(at: NSRange(location: 16, length: 0), among: friends, atMost: 20) != nil, "Backspace")
        #expect(words.listed(at: NSRange(location: 13, length: 2), among: friends, atMost: 20) == nil)
        #expect(words.listed(at: end, among: [], atMost: 20) == nil)
    }
}

import Combine
import Testing
import UIKit

@testable import Nudge

/// The keyboard of a new note's page, on screen: it's up from the tap, before the page has grown (spec 015, "It opens a
/// blank page").
@MainActor @Suite(.serialized) struct NoteKeyboardTests {
    // Break: the keyboard only once the page has grown, or letters lost or out of order as the field moves into the page.
    @Test func lettersTypedWhileThePageGrowsAreAllInTheNote() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let page = screen.write()
        let words = "Noah called, he starts on Tuesday and Priya wants to come too"
        for letter in words {
            let field = try #require(screen.typingIn() as? any UIKeyInput, "The keyboard should be up")
            field.insertText(String(letter))
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(page.text == words)
        #expect(screen.field?.text == words)
    }

    // Break: a second field taking the keyboard over: a key held down at that moment types nothing. Or the field moving
    // into the page while that still grows: iOS then ignores every tap until it has grown. Or its cursor in sight.
    @Test func oneFieldHasTheKeyboardAllAlong() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        var ended = 0
        let ends = NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)
            .sink { _ in ended += 1 }
        defer { ends.cancel() }
        let page = screen.write()
        let first = try #require(screen.typingIn() as? NoteTextView)
        #expect(await eventually { screen.isMoving })
        while screen.isMoving {
            #expect(first.superview === screen.window)
            let cursor = first.convert(first.caretRect(for: first.endOfDocument), to: screen.window)
            #expect(!cursor.intersects(screen.window.bounds))
            #expect(screen.field === first || screen.field?.isUserInteractionEnabled == false)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await eventually { screen.keyboard.field(for: page) == nil })
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.typingIn() === first)
        #expect(first.superview !== screen.window && first.superview?.bounds == first.frame && first.frame.width > 0)
        #expect(ended == 0)
    }

    // Break: a new note opened from its row before it's saved, or an example, covering its words with the keyboard.
    @Test func aNoteWithWordsOpensToRead() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        _ = screen.write("Noah has an interview on Tuesday")
        #expect(screen.opened.page != nil)
        try await Task.sleep(for: .seconds(2))
        #expect(screen.typingIn() == nil)
    }

    // Break: the keyboard left up over the list, with nothing to type in.
    @Test(arguments: [true, false]) func leavingWhileThePageGrowsTakesTheKeyboardWithIt(back: Bool) async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let page = screen.write()
        #expect(screen.typingIn() != nil)
        // By what the page does, not by the clock: on a busy Mac it has grown, and rightly has the keyboard, in no time.
        #expect(await eventually { screen.isMoving })
        #expect(screen.keyboard.field(for: page) != nil)
        if back { screen.opened.page = nil } else { screen.opened.phase = .background }
        #expect(await eventually { screen.isStill(pages: back ? 0 : 1) })
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.keyboard.field(for: page) == nil)
        #expect(screen.typingIn() == nil)
    }

    // Break: New note tapped again as the page opens: the first note stays, or its page takes the keyboard back, and
    // what you type is on neither page. How soon the second tap comes decides which step of the first page it meets.
    @Test(arguments: [0, 1, 2, 10, 100]) func newNoteTappedTwiceIsOnePage(milliseconds: Int) async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let first = screen.write()
        #expect(await eventually { screen.opened.page === first })
        try await Task.sleep(for: .milliseconds(milliseconds))
        let second = screen.write()
        let field = try #require(screen.typingIn() as? NoteTextView)
        var lost = false
        let ends = NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification, object: field)
            .sink { _ in lost = true }
        defer { ends.cancel() }
        field.insertText("Noah ")
        #expect(await eventually { screen.opened.page === second && screen.keyboard.field(for: second) == nil })
        #expect(!lost, "The second page's field should have the keyboard all along")
        #expect(screen.typingIn() === field && screen.field === field)
        field.insertText("called")
        #expect(second.text == "Noah called")
        #expect(first.text.isEmpty)
    }

    // Break: a note still closing taking the keyboard from the next one, opened before it's gone.
    @Test func aNoteStillClosingLeavesTheNextOnesKeyboardUp() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let closing = screen.notes.newPage()
        let next = screen.notes.newPage()
        var opened = false
        screen.keyboard.raise(for: next) { opened = true }
        screen.keyboard.lower(for: closing)
        #expect(screen.typingIn() != nil)
        #expect(await eventually { opened })
        screen.keyboard.lower(for: next)
        #expect(screen.typingIn() == nil)
    }
}

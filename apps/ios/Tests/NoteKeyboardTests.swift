import Combine
import SwiftUI
import Testing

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
        try await type(words, on: screen)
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

    // Break: Edit in a held note's menu opening it to read, or what's typed going anywhere but after its last word.
    @Test func editGoesOnAfterTheLastWord() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let page = screen.notes.newPage("Noah has an interview")
        screen.keyboard.raise(for: page, editing: true) { screen.opened.page = page }
        try await type(" on Tuesday, at the job he wanted", on: screen)
        #expect(page.text == "Noah has an interview on Tuesday, at the job he wanted")
        #expect(screen.field?.text == page.text)
    }

    // Break: Edit on a long note showing its first lines as it grows, or its cursor blinking over the list. Or the page
    // moving once it's there: to the cursor under the keyboard, or to who it's about and its dates.
    @Test func editShowsTheEndOfALongNote() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        // The room iOS's keyboard takes.
        screen.window.rootViewController?.additionalSafeAreaInsets.bottom = 300
        let page = screen.notes.newPage(String(repeating: "Noah called, he starts on Tuesday. ", count: 80))
        screen.keyboard.raise(for: page, editing: true) { screen.opened.page = page }
        #expect(
            await eventually { screen.keyboard.field(for: page) != nil && screen.scroll != nil && screen.endIsInSight },
            "As it grows")
        // The keyboard can still change height here, and the page may move as far as it does, no further.
        func place() -> (page: CGFloat, keyboard: CGFloat)? {
            screen.scroll.map { ($0.contentOffset.y, $0.adjustedContentInset.bottom) }
        }
        var before = place()
        while let field = screen.keyboard.field(for: page) {
            #expect(field.tintColor == .clear)
            if screen.cursorIsInSight { before = place() }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await eventually { screen.field?.isFirstResponder == true })
        try await Task.sleep(for: .seconds(1))
        #expect(screen.cursorIsInSight && screen.rowIsInSight)
        #expect(screen.field?.tintColor != .clear)
        let (was, now) = (try #require(before), try #require(place()))
        let (moved, taller) = (now.page - was.page, now.keyboard - was.keyboard)
        #expect(
            (min(0, taller) - 1...max(0, taller) + 1).contains(moved),
            "Once it's there: \(was), then \(now)")
    }

    // Break: Edit on one note and then a tap on another, before the keyboard is up, opening the first over the second.
    @Test func aTapOnAnotherNoteAfterEditOpensThatOne() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let (first, second) = (screen.notes.newPage("Noah called"), screen.notes.newPage("Priya moved"))
        screen.keyboard.raise(for: first, editing: true) { screen.opened.page = first }
        screen.keyboard.raise(for: second) { screen.opened.page = second }
        #expect(screen.opened.page === second)
        // Longer than Edit waits for a keyboard.
        try await Task.sleep(for: .seconds(1))
        #expect(screen.opened.page === second)
        #expect(screen.keyboard.field(for: first) == nil && screen.typingIn() == nil)
    }

    // Break: a line from another phone, read as Edit opens the note, erased by the first letter, or your words going in
    // before it.
    @Test func aLineFromAnotherPhoneStaysWhenYouGoOn() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let line = {
            NotePage.Line(id: $0, text: $1, writtenOn: "2026-12-21", tags: [], unsure: [], me: nil, dates: [])
        }
        let page = screen.notes.page(Note(id: "n", day: "2026-12-21", version: "v1", lines: [line("a", "Noah called")]))
        let lines = [line("a", "Noah called"), line("b", "He got the job")]
        let read = try JSONEncoder().encode(Note(id: "n", day: "2026-12-21", version: "v2", lines: lines))
        screen.server.answers = [.json(.ok, String(decoding: read, as: UTF8.self))]
        screen.keyboard.raise(for: page, editing: true) { screen.opened.page = page }
        #expect(
            await eventually { page.text == "Noah called\nHe got the job" && screen.keyboard.field(for: page) == nil }
        )
        try await type(", at last", on: screen)
        #expect(page.text == "Noah called\nHe got the job, at last")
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

    // Break: New note tapped again right as its page appears: that page asks for the keyboard its field has just lost, and
    // takes it from the second note's.
    @Test func aPageLeavesTheNextNotesKeyboardAlone() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let (first, second) = (screen.notes.newPage(), screen.notes.newPage())
        var typing = false
        func words() -> NoteField {
            NoteField(
                page: first, chips: [], act: { _, _ in },
                typing: Binding {
                    typing
                } set: {
                    typing = $0
                }, keyboard: screen.keyboard, grown: false)
        }
        screen.keyboard.raise(for: first) {}
        let page = UIHostingController(rootView: words())
        screen.window.rootViewController = page
        screen.window.layoutIfNeeded()
        typing = true
        page.rootView = words()
        screen.keyboard.raise(for: second) {}
        let field = try #require(screen.typingIn() as? NoteTextView)
        try await Task.sleep(for: .milliseconds(500))
        #expect(field.isFirstResponder && field.page === second)
        #expect(!typing)
        screen.keyboard.lower(for: second)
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

    private func type(_ words: String, on screen: NoteOnScreen) async throws {
        for letter in words {
            let field = try #require(screen.typingIn() as? any UIKeyInput, "The keyboard should be up")
            field.insertText(String(letter))
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}

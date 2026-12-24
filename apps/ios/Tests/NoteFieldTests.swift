import Testing
import UIKit

@testable import Nudge

/// The field a note is typed in, on its page on screen (spec 015, "One running list").
@MainActor @Suite(.serialized) struct NoteFieldTests {
    // Break: the keyboard not coming up on a new note, or what's typed not reaching it.
    @Test func whatYouTypeIsInTheNote() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let page = screen.write()
        #expect(await eventually { screen.field?.isFirstResponder == true })
        screen.field?.insertText("Noah called")
        screen.field?.insertText("\n")
        screen.field?.insertText("He got the job")
        #expect(page.text == "Noah called\nHe got the job")
    }

    // Break: words read from the server or cut at the limit moving the cursor, so the next letter lands somewhere else.
    @Test func wordsFromElsewhereLeaveTheCursorWhereItWas() async throws {
        let (screen, page, field) = try await open("Noah called")
        defer { screen.window.isHidden = true }
        /// The cursor's place once the page has these words.
        func cursor(_ words: String) async -> Int {
            page.type(words)
            #expect(await eventually { field.text == words })
            return field.selectedRange.location
        }
        field.selectedRange = NSRange(location: 11, length: 0)
        #expect(await cursor("Noah called\nHe got the job") == 11, "A line below: still after \"called\"")
        #expect(await cursor("Priya moved\nNoah called\nHe got the job") == 23, "A line above: still after \"called\"")
        field.selectedRange = NSRange(location: 38, length: 0)
        #expect(await cursor("Priya moved\n\nNoah called\n\nHe got the job") == 40, "Still at the end")
    }

    // Break: the rest of a word that iOS offers in grey saved before you take it.
    @Test func wordsIOSOffersArentInTheNote() async throws {
        let (screen, page, field) = try await open("Noah ")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        field.setMarkedText("called", selectedRange: NSRange(location: 0, length: 0))
        #expect(field.text == "Noah called")
        #expect(page.text == "Noah ")
        field.unmarkText()
        field.insertText("!")
        #expect(page.text.contains("called"))
    }

    // Break: a word half put together, as in Japanese, ended by its own letters. Or a line from another phone that comes
    // meanwhile not shown, and so deleted with the next letter.
    @Test func aWordHalfPutTogetherAndALineFromElsewhereBothStay() async throws {
        let (screen, page, field) = try await open("Noah ")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        field.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0))
        #expect(page.text == "Noah に")
        try await Task.sleep(for: .milliseconds(300))
        #expect(field.markedTextRange != nil)
        page.type("Noah に\nHe got the job")
        #expect(await eventually { field.text == page.text })
        field.insertText("ほん")
        #expect(page.text == "Noah にほん\nHe got the job")
    }

    // Break: what you've selected let go when the page is drawn again, as when it says Saved.
    @Test func whatYouSelectStaysSelected() async throws {
        let (screen, page, field) = try await open("Noah called")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        field.selectedRange = NSRange(location: 0, length: 4)
        field.show(page.text, in: try #require(field.typingAttributes[.font] as? UIFont))
        #expect(field.selectedRange == NSRange(location: 0, length: 4))
    }

    // Break: undo or a paste not reaching the note, or pasted words keeping the look they were copied with.
    @Test func undoAndPasteReachTheNote() async throws {
        let (screen, page, field) = try await open("Noah")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        let look = field.typingAttributes[.font] as? UIFont
        // Not through the pasteboard: a simulator shares that with the Mac it runs on.
        field.paste(itemProviders: [
            NSItemProvider(
                object: NSAttributedString(string: " called", attributes: [.font: UIFont.boldSystemFont(ofSize: 40)]))
        ])
        #expect(await eventually { page.text == "Noah called" })
        #expect(field.textStorage.attribute(.font, at: 6, effectiveRange: nil) as? UIFont == look)
        field.undoManager?.undo()
        #expect(page.text == "Noah")
    }

    // Break: undo taking out words that came from another phone, because yours were in that place before.
    @Test func undoLeavesALineFromElsewhereAlone() async throws {
        let (screen, page, field) = try await open("Noah")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        field.insertText(" called")
        page.type("Priya moved\nNoah called")
        #expect(await eventually { field.text == page.text })
        field.undoManager?.undo()
        #expect(page.text == "Priya moved\nNoah called")
        field.insertText("!")
        field.undoManager?.undo()
        #expect(page.text == "Priya moved\nNoah called")
    }

    // Break: a line's names and dates drawn over the line below, under the last line cut off by the field's end, or left
    // out of the room as a new line is started. A chip is 26 points tall.
    @Test func eachLineLeavesRoomForWhatItsAbout() async throws {
        let (screen, page, field) = try await open("Noah called on Friday")
        defer { screen.window.isHidden = true }
        /// From the foot of the words before this place to the top of those after it.
        func room(_ place: Int) throws -> CGFloat {
            let end = try #require(field.position(from: field.beginningOfDocument, offset: place))
            let next = try #require(field.position(from: end, offset: 1))
            return field.caretRect(for: next).minY - field.caretRect(for: end).maxY
        }
        func underTheLast() -> CGFloat { field.bounds.height - field.caretRect(for: field.endOfDocument).maxY }
        #expect(await eventually { underTheLast() >= 26 })
        field.keyboard(up: true)
        field.insertText("\nHe got the job")
        #expect(page.text == "Noah called on Friday\nHe got the job")
        #expect(try room(21) >= 26)
        #expect(await eventually { underTheLast() >= 26 })
        field.undoManager?.undo()
        #expect(page.text == "Noah called on Friday")
    }

    // Break: the line you type on in sight, but its names and dates behind the mic and Done.
    @Test func whatTheLastLineIsAboutStaysInSight() async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday.\n", count: 30) + "Priya"
        let (screen, _, field) = try await open(words, keyboard: nil)
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        #expect(await eventually { screen.keyboardIsUp && screen.cursorIsInSight })
        field.insertText(" moves on Friday")
        #expect(await eventually { screen.isInSight(under: 5 + 26) })
    }

    // Break: typing on under the keyboard, or below the end of the page, in a long note. Or a word that goes on to the
    // next line, or Return, taking the cursor out of sight until the next letter. Or a letter typed right after the tap,
    // on a phone that's busy while the keyboard comes up.
    @Test(arguments: [false, true]) func aLongNoteKeepsTheCursorInSight(busy: Bool) async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 80)
        // iOS's own keyboard: this is about the room it leaves.
        let (screen, _, field) = try await open(words, keyboard: nil)
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        for typed in [
            "We ", "can ", "only ", "wait ", "and ", "see ", "what ", "he ", "says ", "\n", "Priya", "\n", "\n",
        ] {
            field.insertText(typed)
            for _ in 1...50 where busy && !screen.keyboardIsUp {
                usleep(200_000)
                try await Task.sleep(for: .milliseconds(1))
            }
            // The page moves a frame later: until then the cursor is where it was.
            try await Task.sleep(for: .milliseconds(100))
            #expect(await eventually { screen.cursorIsInSight }, "After typing \(typed.debugDescription)")
        }
    }

    /// A note with these words, open to read. Its keyboard is an empty one, as in `NoteOnScreen`.
    private func open(
        _ words: String, keyboard: UIView? = UIView()
    ) async throws -> (NoteOnScreen, NotePageStore, NoteTextView) {
        let screen = try await NoteOnScreen()
        let line = NotePage.Line(
            id: "a", text: words, writtenOn: "2026-12-21", tags: [], unsure: [], me: nil, dates: [])
        let note = Note(id: "n", day: "2026-12-21", version: "v1", lines: [line])
        screen.server.answers = [.json(.ok, String(decoding: try JSONEncoder().encode(note), as: UTF8.self))]
        let page = screen.notes.page(note)
        screen.opened.page = page
        #expect(await eventually { screen.field?.text == words && screen.field?.window != nil })
        try await Task.sleep(for: .seconds(1))
        let field = try #require(screen.field)
        #expect(!field.isFirstResponder, "A note opens to read")
        field.inputView = keyboard
        return (screen, page, field)
    }
}

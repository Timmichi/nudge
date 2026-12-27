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

    // Break: the lines below jumping down in one go when a line's chips take one more row, or as a letter is typed on
    // their way.
    @Test func theLinesBelowSlideAsARowGrows() async throws {
        let words = "Noah called\nHe got the job"
        let (screen, page, field) = try await open(words)
        defer { screen.window.isHidden = true }
        func slides(_ view: UIView) -> Bool {
            view.layer.animationKeys()?.contains { $0.hasPrefix("slide") } == true
                || view.subviews.contains(where: slides)
        }
        field.keyboard(up: true)
        field.selectedRange = NSRange(location: 11, length: 0)
        #expect(!slides(field))
        screen.server.answers = [try Self.answer(Self.note(words, days: 6))]
        await page.load()
        #expect(await eventually { slides(field) })
        field.insertText("!")
        #expect(slides(field))
    }

    // Break: a new line's chips drawn over the words below it while its first word is still being put together, as in
    // Japanese; or never shown once it is.
    @Test func chipsWaitForAWordBeingPutTogether() async throws {
        let (screen, page, field) = try await open("Noah called\nHe got the job")
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        field.selectedRange = NSRange(location: 11, length: 0)
        field.insertText("\n")
        field.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        let id = page.lines[1].id
        #expect(await eventually { field.rooms[id] != nil })
        /// The new line's chips show, and end above the words below them.
        func fits() throws -> Bool? {
            guard let top = field.chipsTop(id), let height = field.rooms[id] else { return nil }
            let below = try #require(field.position(from: field.endOfDocument, offset: -1))
            return top + height <= field.caretRect(for: below).minY + 0.5
        }
        #expect(try fits() != false, "While it's put together")
        field.insertText("蚊")
        #expect(page.text == "Noah called\n蚊\nHe got the job")
        #expect(await eventually { (try? fits()) == true }, "Once it's a word")
    }

    // Break: the names and dates of a line higher up behind the mic and Done while you type on it.
    @Test func theChipsOfALineHigherUpStayInSight() async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday.\n", count: 30)
        let (screen, page, field) = try await open(words + "Priya\nTheo called")
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        field.selectedRange = NSRange(location: (words + "Priya" as NSString).length, length: 0)
        let scroll = try #require(screen.scroll)
        // Only its words are over the keyboard.
        let line = field.convert(field.caretRect(for: try #require(field.selectedTextRange).end), to: scroll)
        scroll.contentOffset.y += line.maxY - scroll.bounds.inset(by: scroll.adjustedContentInset).maxY
        field.insertText(" moves on Friday")
        let id = page.lines[30].id
        #expect(
            await eventually {
                guard let top = field.chipsTop(id), let height = field.rooms[id] else { return false }
                let foot = field.convert(CGPoint(x: 0, y: top + height), to: scroll).y
                return foot <= scroll.bounds.inset(by: scroll.adjustedContentInset).maxY + 0.5
            })
        #expect(screen.cursorIsInSight)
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

    // Break: the mic over the friend's face and Done over a date while you write at the end of a long note.
    @Test func theRowUnderTheWordsStaysInSight() async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 80)
        // iOS's own keyboard: this is about what stays above it, and iOS moves the page itself as it comes up.
        let (screen, page, field) = try await open(words, keyboard: nil)
        defer { screen.window.isHidden = true }
        field.keyboard(up: true)
        #expect(await eventually { screen.cursorIsInSight && screen.rowIsInSight }, "Once the keyboard is up")
        for typed in ["We ", "can ", "only ", "wait ", "and ", "see ", "what ", "he ", "says ", "\n", "Priya"] {
            field.insertText(typed)
            try await Task.sleep(for: .milliseconds(100))
            // A new line has no chips until it has words.
            #expect(await eventually { screen.rowIsInSight || typed == "\n" }, "After typing \(typed.debugDescription)")
            #expect(screen.cursorIsInSight)
        }
        page.type("Priya moved\n" + page.text)
        #expect(await eventually { field.text == page.text })
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.rowIsInSight && screen.cursorIsInSight, "After a line from elsewhere")
    }

    // Break: the row growing behind the mic when Nudge finds dates in a long note, while you see the line you write or the
    // page is on its way there.
    @Test(arguments: [false, true]) func theRowStaysInSightAsItGrows(onItsWay: Bool) async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 80)
        let (screen, page, field) = try await open(words)
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        let scroll = try #require(screen.scroll)
        #expect(await eventually { screen.rowIsInSight && !scroll.isScrollAnimating })
        if onItsWay {
            field.selectedRange = NSRange(location: 0, length: 0)
            #expect(await eventually { screen.cursorIsInSight && !scroll.isScrollAnimating })
            field.selectedRange = NSRange(location: (words as NSString).length, length: 0)
            #expect(scroll.isScrollAnimating)
        }
        let row = height(of: field.rooms)
        screen.server.answers = [try Self.answer(Self.note(words, days: 6))]
        await page.load()
        #expect(await eventually { height(of: field.rooms) > row }, "Its dates should take more lines")
        #expect(await eventually { !scroll.isScrollAnimating && screen.rowIsInSight && screen.cursorIsInSight })
    }

    // Break: the page going back to the end while you read further up, when a line comes from another phone, a new date
    // makes the row taller or the keyboard changes its height.
    @Test(arguments: [true, false], [0, 0.5])
    func whereYouReadThePageStaysWhereItIs(cursorAtTheEnd: Bool, reading: CGFloat) async throws {
        let (screen, page, field) = try await open(
            String(repeating: "Noah called, he starts on Tuesday. ", count: 80))
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        let scroll = try #require(screen.scroll)
        if !cursorAtTheEnd { field.selectedRange = NSRange(location: 40, length: 0) }
        #expect(await eventually { screen.cursorIsInSight && !scroll.isScrollAnimating })
        field.textViewDidChange(field)
        scroll.contentOffset.y = scroll.contentSize.height * reading - scroll.adjustedContentInset.top
        let (place, row) = (scroll.contentOffset.y, height(of: field.rooms))
        page.type("Priya moved\n" + page.text)
        #expect(await eventually { field.text == page.text })
        try await Task.sleep(for: .milliseconds(500))
        #expect(scroll.contentOffset.y == place, "After a line from elsewhere")
        page.type(Self.manyDates + "\n" + page.text)
        #expect(await eventually { height(of: field.rooms) > row }, "Its dates should take more lines")
        try await Task.sleep(for: .milliseconds(500))
        #expect(scroll.contentOffset.y == place, "After the row has grown")
        // With the cursor out of sight, iOS itself goes back to it.
        guard screen.cursorIsInSight else { return }
        NotificationCenter.default.post(name: UIResponder.keyboardDidShowNotification, object: nil)
        try await Task.sleep(for: .milliseconds(500))
        #expect(scroll.contentOffset.y == place, "After the keyboard changed its height")
    }

    // Break: words you speak staying behind the mic, with your next letter landing before them.
    @Test(arguments: ["", String(repeating: "Noah called, he starts on Tuesday. ", count: 80)])
    func theCursorGoesAlongWithWordsYouSpeak(typed: String) async throws {
        let (screen, page, field) = try await open(typed)
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        page.type(typed + "Priya moved to Boston, and she wants to have us over once the kitchen is done.")
        #expect(await eventually { field.text == page.text && screen.cursorIsInSight })
        #expect(field.selectedRange.location == (page.text as NSString).length)
    }

    // Break: the page moving to the row when you tap a word higher up to put it right.
    @Test func aboveTheLastLineThePageStaysWhereItIs() async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 80)
        let (screen, _, field) = try await open(words)
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        let scroll = try #require(screen.scroll)
        // As after a small scroll: the last line is over the keyboard, its row isn't.
        scroll.contentOffset.y -= height(of: field.rooms)
        let place = scroll.contentOffset.y
        for back in [60, 200] {
            field.selectedRange = NSRange(location: (words as NSString).length - back, length: 0)
            try await Task.sleep(for: .milliseconds(500))
            #expect(scroll.contentOffset.y == place, "After a tap \(back) letters from the end")
            field.insertText("a")
            try await Task.sleep(for: .milliseconds(500))
            #expect(scroll.contentOffset.y == place, "After a letter there")
        }
        #expect(screen.cursorIsInSight)
    }

    // Break: the line you write going behind the mic when lines come in above it from another phone.
    @Test func theLineYouWriteStaysInSightWhenOthersComeInAboveIt() async throws {
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 80)
        let (screen, page, field) = try await open(words + "\nPriya moved\nTheo called\nAva too")
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        // On the line before the last two, just above the keyboard.
        field.selectedRange = NSRange(location: (words + "\nPriya moved" as NSString).length, length: 0)
        let scroll = try #require(screen.scroll)
        let line = field.convert(field.caretRect(for: try #require(field.selectedTextRange).end), to: scroll)
        scroll.contentOffset.y += line.maxY - scroll.bounds.inset(by: scroll.adjustedContentInset).maxY
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.cursorIsInSight)
        page.type("Leo called\nMia moved\nSam too\n" + page.text)
        #expect(await eventually { field.text == page.text })
        #expect(await eventually { screen.cursorIsInSight })
    }

    // Break: a paste longer than the page has room for leaving the cursor far below, or the row behind the mic. The second
    // one goes over a note's limit and is cut right after.
    @Test(arguments: [30, 700]) func aPasteAtTheEndStaysInSight(lines: Int) async throws {
        let (screen, page, field) = try await open(String(repeating: "Noah called, he starts on Tuesday. ", count: 80))
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        let pasted = String(repeating: "\nNoah called, he starts on Tuesday.", count: lines)
        field.insertText(pasted)
        #expect(await eventually { screen.cursorIsInSight && screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        #expect(screen.cursorIsInSight && screen.rowIsInSight, "Once it's still")
        #expect(page.text.hasSuffix(pasted) == (lines == 30), "Only the long one should be cut")
    }

    // Break: a scroll that comes before the page has grown around a paste doing nothing, with the cursor left far below.
    // By itself that happens about one time in five. Here the scroll waits in line right behind the paste, so the page
    // can't grow in between, and the one the page asks for later is left out.
    @Test func aScrollBeforeThePageHasGrownStillShowsThePaste() async throws {
        let (screen, _, field) = try await open(String(repeating: "Noah called, he starts on Tuesday. ", count: 80))
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        try await Task.sleep(for: .seconds(1))
        Task {
            field.insertText(String(repeating: "\nNoah called, he starts on Tuesday.", count: 30))
            field.typed = false
        }
        field.showBelowNext()
        #expect(await eventually { field.text.hasSuffix("Tuesday.") })
        #expect(await eventually { screen.cursorIsInSight && screen.rowIsInSight })
    }

    // Break: the row pushing the line you write out of sight when there's no room for both, or a line from another phone
    // doing so.
    @Test func withoutRoomForTheRowTheLineStaysInSight() async throws {
        let (screen, page, field) = try await open(String(repeating: "Noah called, he starts on Tuesday. ", count: 80))
        defer { screen.window.isHidden = true }
        try await keyboardUp(for: field)
        #expect(await eventually { screen.rowIsInSight })
        let scroll = try #require(screen.scroll)
        let room = scroll.bounds.inset(by: scroll.adjustedContentInset).height
        screen.window.rootViewController?.additionalSafeAreaInsets.top = room - 45
        try await Task.sleep(for: .milliseconds(500))
        for typed in ["ok", "\n", "Priya"] {
            field.insertText(typed)
            try await Task.sleep(for: .milliseconds(500))
            #expect(screen.cursorIsInSight, "After typing \(typed.debugDescription)")
            #expect(!screen.rowIsInSight, "There should be no room for it here")
        }
        page.type("Priya moved\n" + page.text)
        #expect(await eventually { field.text == page.text })
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.cursorIsInSight, "After a line from elsewhere")
    }

    // Break: a long paste into a new note showing over the page while that is still opening.
    @Test func aLongPasteStaysAboveTheScreenUntilThePageIsOpen() async throws {
        let screen = try await NoteOnScreen()
        defer { screen.window.isHidden = true }
        let page = screen.write()
        let field = try #require(screen.keyboard.field(for: page))
        let words = String(repeating: "Noah called, he starts on Tuesday. ", count: 240)
        field.insertText(words)
        #expect(field.height(at: field.bounds.width) > field.bounds.height, "Longer than the screen")
        #expect(field.frame.maxY <= 0)
        #expect(await eventually { screen.field === field && screen.cursorIsInSight })
        #expect(page.text == words)
    }

    /// At most two dates a line show as tags.
    private static let manyDates =
        "Here on Wednesday and Thursday.\nThen on Friday and Saturday.\nThen on Sunday and Monday."

    /// Brings the empty keyboard up. iOS says it's there only for one that takes up room, once it has risen.
    private func keyboardUp(for field: NoteTextView) async throws {
        field.keyboard(up: true)
        try await Task.sleep(for: .milliseconds(400))
        NotificationCenter.default.post(name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    /// How tall every line's chips are together.
    private func height(of rooms: [String: CGFloat]) -> CGFloat { rooms.values.reduce(0, +) }

    /// A note with a line for each row of `words`. In the first one Nudge found this many days, each about someone it can't
    /// tell.
    private static func note(_ words: String, days: Int = 0) -> Note {
        let dates = (0..<days).map {
            NotePage.Line.LineDate(place: $0 + 1, on: "2027-01-1\($0)", until: nil, span: "day", sure: true)
        }
        let unsure = (0..<days).map { NotePage.Line.Unsure(said: "her sister \($0)", friendIds: []) }
        let lines = words.components(separatedBy: "\n").enumerated().map { place, words in
            NotePage.Line(
                id: "line-\(place)", text: words, writtenOn: "2026-12-21", tags: [], unsure: place == 0 ? unsure : [],
                me: nil, dates: place == 0 ? dates : [])
        }
        return Note(id: "n", day: "2026-12-21", version: "v1", lines: lines)
    }

    private static func answer(_ note: Note) throws -> FakeServer.Answer {
        .json(.ok, String(decoding: try JSONEncoder().encode(note), as: UTF8.self))
    }

    /// A note with these words, open to read. Its keyboard is an empty one, as in `NoteOnScreen`.
    private func open(
        _ words: String, keyboard: UIView? = UIView()
    ) async throws -> (NoteOnScreen, NotePageStore, NoteTextView) {
        let screen = try await NoteOnScreen()
        let note = Self.note(words)
        screen.server.answers = [try Self.answer(note)]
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

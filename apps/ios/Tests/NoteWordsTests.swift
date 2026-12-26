import SwiftUI
import Testing

@testable import Nudge

/// What the list says about days and words.
@MainActor struct NoteWordsTests {
    // Break: another year's note reading as this year's, or today's as a date.
    @Test func aDaysLabel() {
        #expect(NoteDays.label("2026-12-21", today: "2026-12-21") == "Today")
        #expect(NoteDays.label("2026-12-20", today: "2026-12-21") == "Sunday, Dec 20")
        #expect(NoteDays.label("2025-12-12", today: "2026-12-21") == "Friday, Dec 12, 2025")
    }

    // Break: Copy on a held note taking only the words the row has room for, or its lines run together. On a clipboard
    // of its own: a simulator shares the usual one with the Mac it runs on.
    @Test func copyTakesEveryWord() throws {
        let board = try #require(UIPasteboard(name: UIPasteboard.Name("note-\(UUID())"), create: true))
        let long = String(repeating: "Long call with Noah tonight. ", count: 30)
        NoteListRow(
            day: "Today", lines: [long, "He got the job"], tags: [], dates: [], cardEdge: 0,
            uncovered: .constant(false), tap: {}, open: {}, edit: {},
            delete: {}
        )
        .copy(to: board)
        #expect(board.string == long + "\n\nHe got the job")
    }

    // Break: in dark, where a card is see-through, a held note settling over its row lighter than it, then snapping back.
    @Test func aSettlingNoteHidesItsRow() async throws {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        defer { window.isHidden = true }
        let (list, row) = (UIScrollView(frame: window.bounds), HeldNote<EmptyView>.Cover())
        row.frame = CGRect(x: 16, y: 100, width: 300, height: 60)
        list.addSubview(row)
        window.addSubview(list)
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(200))
        let menu = UIContextMenuInteraction(delegate: row)
        let settling = row.contextMenuInteraction(
            menu, configuration: UIContextMenuConfiguration(), dismissalPreviewForItemWithIdentifier: "" as NSString)
        #expect(settling?.view.backgroundColor?.cgColor.alpha == 1)
    }

    // Break: "he" read as a name because Henry and Hector start with it ("Which he?"), or a word with no friends to
    // show read as a name. Spec 015: "Sam?" when two friends share the name, "Who?" for any other word.
    @Test func whoIsForAnyWordThatIsntAName() {
        #expect(NoteChips.isName("Sam", of: ["Sam Kim", "Sam Ortiz"]))
        #expect(!NoteChips.isName("he", of: ["Henry Park", "Hector Ruiz"]))
        #expect(!NoteChips.isName("She", of: ["Shelly Tran", "Sheila Moss"]))
        #expect(!NoteChips.isName("she", of: []))
    }
}

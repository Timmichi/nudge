import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// A friend picked with @, in the box (specs/015-notes, "Picking a friend with @"): the real field, on screen.
@MainActor struct MarkedNamesTests {
    @Observable final class Written {
        var words = MentionedText()
        var cursor = NSRange()
        /// A card's words, while the box is their editor.
        var card: String?
    }

    private struct Box: View {
        @Bindable var written: Written
        @FocusState private var typing: Bool

        var body: some View {
            ActionBox(
                text: Binding($written.card) ?? $written.words.typed(cursor: $written.cursor), listening: false,
                onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {},
                editing: written.card == nil
                    ? nil
                    : .init(
                        title: "Changing the words", placeholder: "", returnKeeps: true, canKeep: true, cancel: {},
                        keep: {}),
                names: written.words.marks.map(\.range), cursor: written.card == nil ? $written.cursor : nil)
        }
    }

    private static func friend(_ first: String, _ last: String) -> FriendItem {
        FriendItem(
            id: "\(first) \(last)", name: first, firstName: first, middleName: nil, lastName: last, contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }

    private let friends = [friend("Sam", "Lee"), friend("Sam", "Ortiz")]

    /// A box you're writing in, empty or with words you left there.
    private func opened(_ written: Written = Written()) async throws -> (Written, UITextView, UIWindow) {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Box(written: written))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let field = try #require(Self.field(in: window))
        // An empty keyboard of its own: iOS can lose the real one's process, as on GitHub's Macs.
        field.inputView = UIView()
        try #require(await eventually { field.isFirstResponder || field.becomeFirstResponder() })
        return (written, field, window)
    }

    /// The box with "Dinner with Sam Lee " in it, picked from "@sa", and "on Sunday" typed after it.
    private func picked() async throws -> (Written, UITextView, UIWindow) {
        let (written, field, window) = try await opened()
        field.insertText("Dinner with @sa")
        #expect(await eventually { written.cursor.location == 15 }, "The box should say where the cursor is")
        let asked = try #require(written.words.asked(at: written.cursor.location))
        let after = written.words.pick(friends[0], for: asked, among: friends)
        written.cursor = NSRange(location: try #require(after), length: 0)
        #expect(await eventually { field.text == "Dinner with Sam Lee " && field.selectedRange.location == 20 })
        field.insertText("on Sunday")
        #expect(await eventually { written.words.text == "Dinner with Sam Lee on Sunday" })
        return (written, field, window)
    }

    private static func field(in view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }

    /// The words in the marked name's heavier letters.
    private func heavy(_ field: UITextView) -> [String] {
        let words = field.textStorage
        guard words.length > 0, let plain = words.attribute(.font, at: 0, effectiveRange: nil) as? UIFont else {
            return []
        }
        var found: [String] = []
        words.enumerateAttribute(.font, in: NSRange(location: 0, length: words.length)) { font, range, _ in
            if font as? UIFont != plain { found.append((words.string as NSString).substring(with: range)) }
        }
        return found
    }

    /// The tags behind the marked names, as one shape's box; empty with none.
    private func tags(in view: UIView) -> CGRect? {
        if String(describing: type(of: view)) == "Tags" {
            return (view.layer.sublayers?.first as? CAShapeLayer)?.path?.boundingBoxOfPath
        }
        return view.subviews.lazy.compactMap { tags(in: $0) }.first
    }

    /// Break: the mark gone, or on other letters, once you type on or move the cursor: SwiftUI puts the field's own
    /// letters back each time.
    @Test func theNameStaysMarked() async throws {
        let (_, field, window) = try await picked()
        defer { window.isHidden = true }
        #expect(await eventually { heavy(field) == ["Sam Lee"] })
        #expect(try #require(tags(in: window)).width > 0)
        field.selectedRange = NSRange(location: 3, length: 0)
        try await Task.sleep(for: .milliseconds(200))
        #expect(heavy(field) == ["Sam Lee"])
        field.insertText("x")
        #expect(await eventually { field.text.hasPrefix("Dinxner") && heavy(field) == ["Sam Lee"] })
    }

    /// Break: the name losing its mark, and the line moving, each time iOS offers words in grey after the cursor. Or the
    /// offered words losing their own look.
    @Test func theNameStaysMarkedWhileIOSOffersWords() async throws {
        let (written, field, window) = try await picked()
        defer { window.isHidden = true }
        #expect(await eventually { heavy(field) == ["Sam Lee"] })
        let cursor = field.caretRect(for: try #require(field.selectedTextRange).end)
        field.setMarkedText(" at noon", selectedRange: NSRange(location: 0, length: 0))
        #expect(await eventually { written.words.text == "Dinner with Sam Lee on Sunday at noon" })
        let words = field.textStorage
        let offered = words.attributedSubstring(from: NSRange(location: 29, length: 8))
        // As the field does by itself: its one look back over the words you typed.
        let typed = NSRange(location: 0, length: 29)
        let plain = try #require(words.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        words.beginEditing()
        words.addAttribute(.font, value: plain, range: typed)
        words.removeAttribute(.kern, range: typed)
        words.endEditing()
        try await Task.sleep(for: .milliseconds(200))
        #expect(field.markedTextRange != nil, "iOS should still offer them")
        #expect(heavy(field) == ["Sam Lee"])
        #expect(field.caretRect(for: try #require(field.selectedTextRange).end) == cursor, "The line should stay put")
        #expect(try #require(tags(in: window)).width > 0)
        #expect(words.attributedSubstring(from: NSRange(location: 29, length: 8)) == offered)
    }

    /// Backspace after a name takes all of it, once. Break: one letter gone, the letters back as the field sends the same
    /// change a second time, or the name's tag left behind.
    @Test func backspaceTakesTheWholeName() async throws {
        let (written, field, window) = try await picked()
        defer { window.isHidden = true }
        field.selectedRange = NSRange(location: 19, length: 0)
        #expect(await eventually { written.cursor.location == 19 })
        field.deleteBackward()
        #expect(await eventually { field.text == "Dinner with  on Sunday" && field.selectedRange.location == 12 })
        try await Task.sleep(for: .milliseconds(200))
        #expect(written.words.text == "Dinner with  on Sunday")
        #expect(written.words.friendIds.isEmpty)
        #expect(heavy(field).isEmpty)
        #expect(try #require(tags(in: window)).isEmpty, "Its tag should go with it")
    }

    /// Break: the box opened again with words you left in it, or with a name typed for you, and the next letters going inside
    /// them: "Nrunsoah ".
    @Test(arguments: [(5, "Noah runs"), (4, "Noahruns ")])
    func anOpenedBoxGoesOnWhereYouWere(cursor: Int, then: String) async throws {
        let left = Written()
        _ = left.words.type("Noah ")
        left.cursor = NSRange(location: cursor, length: 0)
        let (written, field, window) = try await opened(left)
        defer { window.isHidden = true }
        field.insertText("runs")
        #expect(await eventually { written.words.text == then }, "The box has \(written.words.text)")
        #expect(await eventually { written.cursor.location == cursor + 4 })
    }

    /// Break: the box losing where the cursor is when you type faster than the screen redraws, so the list doesn't open, or
    /// putting it back a letter: "Dinner wih t".
    @Test func theBoxKeepsUpWithFastTyping() async throws {
        let words = "Dinner with Leo at the new ramen place"
        for _ in 0..<8 {
            let (written, field, window) = try await opened()
            defer { window.isHidden = true }
            for letter in words {
                field.insertText(String(letter))
                await Task.yield()
            }
            #expect(await eventually { written.cursor.location == words.count })
            #expect(field.text == words)
        }
    }

    /// Break: a long paste cut short, or the box letting go of the keyboard after it.
    @Test func aLongPasteAllGoesIn() async throws {
        let (written, field, window) = try await opened()
        defer { window.isHidden = true }
        let words = String(String(repeating: "Dinner with Noah on Friday at seven. ", count: 60).prefix(1990))
        // Not through the pasteboard: a simulator shares that with the Mac it runs on.
        field.paste(itemProviders: [NSItemProvider(object: words as NSString)])
        #expect(await eventually { written.words.text == words && field.text == words })
        #expect(await eventually { written.cursor.location == 1990 })
        #expect(field.isFirstResponder)
    }

    /// Break: the cursor counted in another way than the marks, so a list never opens after an emoji or an accent.
    @Test func theCursorCountsAsTheMarksDo() async throws {
        let (written, field, window) = try await opened()
        defer { window.isHidden = true }
        field.insertText("José 🎂 @sa")
        #expect(await eventually { written.cursor == NSRange(location: 11, length: 0) })
        #expect(written.words.asked(at: written.cursor.location)?.typed == "sa")
    }

    /// Break: a card's words opened with the cursor where it was in your message, or your message back with the card's.
    @Test func aCardsWordsHaveTheirOwnCursor() async throws {
        let (written, field, window) = try await opened()
        defer { window.isHidden = true }
        field.insertText("Dinner with @sa")
        #expect(await eventually { written.cursor.location == 15 })
        field.selectedRange = NSRange(location: 14, length: 0)
        #expect(await eventually { written.cursor.location == 14 })
        written.card = "Call Leo about the boat on Sunday"
        #expect(await eventually { field.text == written.card && field.selectedRange.location == 33 })
        field.selectedRange = NSRange(location: 4, length: 0)
        try await Task.sleep(for: .milliseconds(200))
        #expect(written.cursor.location == 14)
        written.card = nil
        #expect(await eventually { field.text == "Dinner with @sa" && field.selectedRange.location == 14 })
        #expect(written.cursor.location == 14)
    }
}

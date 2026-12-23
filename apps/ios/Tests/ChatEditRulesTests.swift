import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The small rules inside NudgeUI's chat card parts (spec 010, "Changing a card by hand").
struct ChatEditRulesTests {
    /// Return keeps the words only when ✓ would: on empty words it does nothing (from the Claude review on #566).
    /// Break: Return keeping a card with no words while ✓ is faded.
    @Test func returnOnEmptyWordsKeepsNothing() {
        let edited = ActionBox.Editing.typed("\n", returnKeeps: true, canKeep: false)
        #expect(edited.words == "")
        #expect(!edited.keeps)
    }

    /// Return keeps the words; a line break pasted in the middle is a space and keeps nothing. Break: "Dinner with
    /// Noah\nat Lucia's" saved as "Dinner with Noahat Lucia's" and the editor closing on a paste.
    @Test func aPastedLineBreakIsASpace() {
        #expect(ActionBox.Editing.typed("Dinner\n", returnKeeps: true, canKeep: true) == ("Dinner", true))
        let pasted = ActionBox.Editing.typed("Dinner with Noah\nat Lucia's", returnKeeps: true, canKeep: true)
        #expect(pasted.words == "Dinner with Noah at Lucia's")
        #expect(!pasted.keeps)
    }

    /// The box and the editor are one text field, so the keyboard stays up from your message to a card's words and back.
    /// Break: a field each, where the whole keyboard went in one frame and slid back up.
    @MainActor @Test func theBoxKeepsItsFieldAsACardsEditor() async throws {
        let card = OpenCard()
        let window = try Self.show(card)
        defer { window.isHidden = true }
        #expect(await eventually { Self.field(in: window)?.isFirstResponder == true })
        let box = try #require(Self.field(in: window))

        for open in [true, false] {
            let before = card.height
            card.open = open
            #expect(await eventually { card.height != before }, "The box changes, open: \(open)")
            #expect(Self.field(in: window) === box, "The same field, open: \(open)")
            #expect(box.isFirstResponder, "With the keyboard, open: \(open)")
        }
    }

    /// Return closes the box from the height it had, on one line of words or two. Break: a line taller first, for the
    /// line break it types, or held at the last card's height.
    @MainActor @Test func returnLeavesTheBoxItsHeight() async throws {
        let card = OpenCard()
        let window = try Self.show(card)
        defer { window.isHidden = true }
        #expect(await eventually { Self.field(in: window)?.isFirstResponder == true && card.height > 0 })
        let closed = card.height
        let box = try #require(Self.field(in: window) as? any UITextInput)

        let long = "Help Noah move his couch and his piano on Saturday"
        var opens: [CGFloat] = []
        for words in [long, "Dinner with Noah", long] {
            card.words = words
            card.open = true
            #expect(await eventually { card.height > closed })
            try await Task.sleep(for: .milliseconds(200))
            let open = card.height
            opens.append(open)
            card.seen = []
            box.insertText("\n")
            #expect(await eventually { !card.open && card.height == closed })
            #expect(card.seen.allSatisfy { $0 == open || $0 == closed }, "\(words): \(open) to \(closed), \(card.seen)")
        }
        #expect(opens[0] > opens[1], "The long words take two lines")
    }

    /// Return on empty words does nothing, to the box either. Break: a blank line left in it.
    @MainActor @Test func returnOnEmptyWordsLeavesTheBox() async throws {
        let card = OpenCard()
        card.words = ""
        card.open = true
        let window = try Self.show(card)
        defer { window.isHidden = true }
        #expect(await eventually { Self.field(in: window)?.isFirstResponder == true && card.height > 0 })
        // Return in the box's first instant can leave it a line taller. Nobody is that quick, so it settles first.
        try await Task.sleep(for: .milliseconds(200))
        let before = card.height
        let box = try #require(Self.field(in: window) as? any UITextInput)
        box.insertText("\n")
        #expect(await eventually { !box.hasText })
        try await Task.sleep(for: .milliseconds(300))
        #expect(card.open)
        #expect(card.height == before)
        #expect(!box.hasText)
    }

    @Observable final class OpenCard {
        var open = false
        var words = "Dinner with Noah"
        var height: CGFloat = 0
        /// Every height since a test last emptied it.
        var seen: [CGFloat] = []
    }

    @MainActor private static func show(_ card: OpenCard) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BoxOnACard(card: card))
        window.makeKeyAndVisible()
        return window
    }

    private struct BoxOnACard: View {
        @Bindable var card: OpenCard
        @State private var message = "Hi"
        @FocusState private var typing: Bool

        var body: some View {
            ActionBox(
                text: card.open ? $card.words : $message, listening: false, onSoftPage: true, typing: $typing,
                onSpeak: {},
                onSend: {},
                editing: card.open
                    ? .init(
                        title: "Changing the words", placeholder: "What will you do?", returnKeeps: true,
                        canKeep: !card.words.isEmpty, cancel: {}, keep: { card.open = false }) : nil
            )
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                card.height = $0
                card.seen.append($0)
            }
            .onAppear { typing = true }
        }
    }

    @MainActor private static func field(in view: UIView) -> UIView? {
        if view is any UITextInput { return view }
        for inside in view.subviews {
            if let found = field(in: inside) { return found }
        }
        return nil
    }
}

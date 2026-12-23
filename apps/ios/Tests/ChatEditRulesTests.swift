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
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BoxOnACard(card: card))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        let box = try #require(Self.field(in: window))
        #expect(box.isFirstResponder)

        for open in [true, false] {
            card.open = open
            try await Task.sleep(for: .milliseconds(500))
            #expect(Self.field(in: window) === box, "The same field, open: \(open)")
            #expect(box.isFirstResponder, "With the keyboard, open: \(open)")
        }
    }

    @Observable final class OpenCard {
        var open = false
    }

    private struct BoxOnACard: View {
        let card: OpenCard
        @State private var message = "Hi"
        @State private var words = "Dinner with Noah"
        @FocusState private var typing: Bool

        var body: some View {
            ActionBox(
                text: card.open ? $words : $message, listening: false, onSoftPage: true, typing: $typing, onSpeak: {},
                onSend: {},
                editing: card.open
                    ? .init(
                        title: "Changing the words", placeholder: "What will you do?", returnKeeps: true, canKeep: true,
                        cancel: {}, keep: {}) : nil
            )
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

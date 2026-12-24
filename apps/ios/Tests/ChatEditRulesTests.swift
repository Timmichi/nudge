import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The small rules inside NudgeUI's chat card parts (spec 010, "Changing a card by hand").
struct ChatEditRulesTests {
    /// Return keeps the words wherever the cursor is. Break: after "Dinner" in "Dinner with Noah", a space more and the
    /// editor still open.
    @MainActor @Test func returnInTheMiddleKeepsTheWords() async throws {
        let card = OpenCard()
        card.open = true
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        let cursor = try #require(box.position(from: box.beginningOfDocument, offset: "Dinner".count))
        box.selectedTextRange = box.textRange(from: cursor, to: cursor)
        box.insertText("\n")
        #expect(await eventually { !card.open })
        #expect(card.words == "Dinner with Noah")
    }

    /// A pasted line break is a space, on the card and in the box, and keeps nothing. Break: "Noahat Lucia's", the
    /// editor closing on a paste, or the box on two lines while the card has one.
    @MainActor @Test func aPastedLineBreakIsASpace() async throws {
        let card = OpenCard()
        card.open = true
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        box.selectedTextRange = box.textRange(from: box.endOfDocument, to: box.endOfDocument)
        box.insertText(" and Sam\nat Lucia's")
        #expect(await eventually { Self.shown(box) == "Dinner with Noah and Sam at Lucia's" })
        #expect(card.words == "Dinner with Noah and Sam at Lucia's")
        #expect(card.open)
        // One that ends in a line break, which the field sends twice, and one over all the words.
        box.insertText(", 7 PM\n")
        #expect(await eventually { Self.shown(box) == "Dinner with Noah and Sam at Lucia's, 7 PM" })
        #expect(card.open)
        box.selectedTextRange = box.textRange(from: box.beginningOfDocument, to: box.endOfDocument)
        box.insertText("Lunch\nwith Sam")
        #expect(await eventually { Self.shown(box) == "Lunch with Sam" })
        #expect(card.words == "Lunch with Sam")
        #expect(card.open)
    }

    /// The box and the editor are one text field, so the keyboard stays up from your message to a card's words and back.
    /// Break: a field each, where the whole keyboard went in one frame and slid back up.
    @MainActor @Test func theBoxKeepsItsFieldAsACardsEditor() async throws {
        let card = OpenCard()
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)

        for open in [true, false] {
            let before = card.height
            card.open = open
            #expect(await eventually { card.height != before }, "The box changes, open: \(open)")
            // At once, and once it's drawn: SwiftUI can swap the field a moment after the box has its new height.
            for wait in [0, 200] {
                try await Task.sleep(for: .milliseconds(wait))
                #expect(Self.field(in: window) === box, "The same field, open: \(open), after \(wait) ms")
                #expect(box.isFirstResponder, "With the keyboard, open: \(open), after \(wait) ms")
            }
        }
    }

    /// Return closes the box from the height it had, on one line of words or two. Break: a line taller first, for the
    /// line break it types, or held at the last card's height.
    @MainActor @Test func returnLeavesTheBoxItsHeight() async throws {
        let card = OpenCard()
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        let closed = card.height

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

    /// Return as the box opens keeps the words, and the box is never drawn taller than it opens. Break: the box not held
    /// at its height, so it grows a line for the line break Return types.
    @MainActor @Test func anEarlyReturnLeavesTheBoxItsHeight() async throws {
        let card = OpenCard()
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        let closed = card.height
        card.open = true
        #expect(await eventually { card.height != closed })
        try await Task.sleep(for: .milliseconds(200))
        let open = card.height
        card.open = false
        #expect(await eventually { card.height == closed })

        // The height each time the run loop goes to sleep, after Core Animation has sent its changes to the screen. A
        // layout may measure one that the next puts right before then, on a busy Mac now and then a line taller.
        let looks = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 3_000_000
        ) { _, _ in
            MainActor.assumeIsolated { if card.drawn.last != card.height { card.drawn.append(card.height) } }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), looks, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), looks, .commonModes) }

        // As the chat opens and closes it.
        card.motion = NudgeMotion.settle
        for wait in [0, 2, 5, 10, 15, 20, 30, 40, 60, 80, 120] {
            withAnimation(card.motion) { card.open = true }
            // Once the box holds the card's words: until it's drawn, a Return is still for your message.
            #expect(await eventually { Self.shown(box) == card.words })
            try await Task.sleep(for: .milliseconds(wait))
            card.drawn = []
            box.insertText("\n")
            // Drawn closed, with your message back in it: opened again before that, the next Return came too soon.
            #expect(
                await eventually { !card.open && Self.shown(box) == "Hi" && card.drawn.last == closed },
                "After \(wait) ms")
            #expect(card.drawn.allSatisfy { $0 <= max(open, closed) }, "After \(wait) ms: \(card.drawn)")
            #expect(card.words == "Dinner with Noah")
        }
    }

    /// Return works in a box opened again right after the last one. Break: the last Return's line break still in it, so
    /// the next one looked like a paste and the box stayed open.
    @MainActor @Test func returnWorksInABoxOpenedAgainAtOnce() async throws {
        let card = OpenCard()
        card.motion = NudgeMotion.settle
        card.open = true
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        try await Task.sleep(for: .milliseconds(200))

        box.insertText("\n")
        // As soon as it's closed, before that has been drawn.
        for _ in 0..<1000 where card.open { await Task.yield() }
        #expect(!card.open)
        withAnimation(card.motion) { card.open = true }
        #expect(await eventually { Self.shown(box) == card.words }, "The words, without the line break")
        box.insertText("\n")
        #expect(await eventually { !card.open && Self.shown(box) == "Hi" })
    }

    /// Return on empty words does nothing, to the box either. Break: a blank line left in it, or there for a moment.
    @MainActor @Test func returnOnEmptyWordsLeavesTheBox() async throws {
        let card = OpenCard()
        card.words = ""
        card.open = true
        let window = try Self.show(card)
        defer { window.isHidden = true }
        let box = try await Self.boxWithKeyboard(in: window, card)
        // Return in the box's first instant can leave it a line taller. Nobody is that quick, so it settles first.
        try await Task.sleep(for: .milliseconds(200))
        let before = card.height
        card.seen = []
        box.insertText("\n")
        #expect(await eventually { !box.hasText })
        try await Task.sleep(for: .milliseconds(300))
        #expect(card.open)
        #expect(card.height == before)
        #expect(card.seen.allSatisfy { $0 == before }, "\(before): \(card.seen)")
        #expect(!box.hasText)
    }

    @Observable final class OpenCard {
        var open = false
        var words = "Dinner with Noah"
        var height: CGFloat = 0
        /// Every height since a test last emptied it.
        var seen: [CGFloat] = []
        /// Only those that reached the screen, for the test that asks for them.
        var drawn: [CGFloat] = []
        /// How Return closes the editor; nil for at once.
        var motion: Animation?
    }

    @MainActor private static func show(_ card: OpenCard) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BoxOnACard(card: card))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        // The box gets an empty keyboard of its own. The real one runs in a process of its own, and when iOS loses its
        // link to that, as on GitHub's Macs, it takes the keyboard from the box.
        let box = try #require(field(in: window) as? UITextView)
        box.inputView = UIView()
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
                        canKeep: !card.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, cancel: {},
                        keep: { withAnimation(card.motion) { card.open = false } }) : nil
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

    /// The box's field, once it has the keyboard. SwiftUI asks for it once, as the box appears. On a busy GitHub Mac
    /// that has come to nothing, so after a second this asks too.
    @MainActor private static func boxWithKeyboard(
        in window: UIWindow, _ card: OpenCard
    ) async throws -> any UIView & UITextInput {
        let start = ContinuousClock.now
        let up = await eventually {
            guard card.height > 0, let field = Self.field(in: window) else { return false }
            return field.isFirstResponder
                || (ContinuousClock.now - start > .seconds(1) && field.becomeFirstResponder())
        }
        let box = try #require(field(in: window) as? any UIView & UITextInput)
        #expect(
            up,
            """
            The box never got the keyboard: height \(card.height), key window \(window.isKeyWindow), \
            can have it \(box.canBecomeFirstResponder), scene \(window.windowScene?.activationState.rawValue ?? -9)
            """)
        return box
    }

    /// The words the box holds on screen.
    @MainActor private static func shown(_ box: any UITextInput) -> String? {
        box.textRange(from: box.beginningOfDocument, to: box.endOfDocument).flatMap(box.text(in:))
    }

    @MainActor private static func field(in view: UIView) -> UIView? {
        if view is any UITextInput { return view }
        for inside in view.subviews {
            if let found = field(in: inside) { return found }
        }
        return nil
    }
}

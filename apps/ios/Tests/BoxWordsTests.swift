import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// The box while iOS offers the rest of a word in grey, which SwiftUI's field counts as typed. The box has an empty
/// keyboard here (GitHub's Macs lose the real one), so the tests make the calls the real one was seen making.
@MainActor struct BoxWordsTests {
    /// Break: "On sunday" sent when you typed "On sund".
    @Test func aWordIOSOffersIsntSent() async throws {
        let chat = Chat()
        try await open(Box(chat: chat)) { field, screen in
            try await type(in: field) { $0.insertText("On sund") }
            let send = try await VoiceOver.find("Send", in: screen)
            try await type(in: field) { $0.offer("ay") }
            #expect(field.text == "On sunday")
            #expect(press(send, with: field))
            #expect(chat.sent == ["On sund"])
            #expect(await eventually { !field.hasText }, "Left in the box: \(field.text ?? "")")
        }
    }

    /// The same in Today's small box.
    @Test func aWordIOSOffersIsntSentFromToday() async throws {
        let chrome = ChromeState()
        chrome.draft = "On sund"
        var sent: [String] = []
        try await open(today(chrome) { sent.append($0.text) }, opening: chrome) { field, screen in
            let send = try await VoiceOver.find("Send", in: screen)
            try await type(in: field) { $0.offer("ay") }
            #expect(field.text == "On sunday")
            #expect(press(send, with: field))
            #expect(sent == ["On sund"])
        }
    }

    /// A friend's page opens the box with their name typed, and its keyboard a moment later. Break: the name cut short, or
    /// still in the box once it's sent.
    @Test(arguments: [false, true]) func aNameAFriendsPageTypedIsSent(keyboardUp: Bool) async throws {
        let chrome = ChromeState()
        chrome.draft = "Noah "
        chrome.boxWaits = true
        var sent: [String] = []
        let bottom = today(chrome) {
            sent.append($0.text)
            chrome.draft = ""
        }
        try await open(bottom, opening: chrome) { field, screen in
            #expect(field.text == "Noah ")
            let send = try await VoiceOver.find("Send", in: screen)
            if keyboardUp {
                chrome.boxWaits = false
                #expect(await eventually { field.isFirstResponder })
            }
            #expect(send.accessibilityActivate())
            #expect(sent == ["Noah "])
            #expect(await eventually { !field.hasText }, "Left in the box: \(field.text ?? "")")
        }
    }

    /// Break: the offered word sent after a friend you picked with @, or the pick lost as the word is left out.
    @Test func aPickedFriendIsSentWithoutTheOffer() async throws {
        let chrome = ChromeState()
        chrome.draft = "Dinner with @sa"
        var sent: [MentionedText] = []
        try await open(today(chrome) { sent.append($0) }, opening: chrome) { field, screen in
            try await type(in: field) { _ in }
            #expect(try await VoiceOver.find("Sam Lee", in: screen).accessibilityActivate())
            #expect(await eventually { field.text == "Dinner with Sam Lee " && field.selectedRange.location == 20 })
            try await type(in: field) {
                $0.insertText("on sund")
                $0.offer("ay")
            }
            #expect(press(try await VoiceOver.find("Send", in: screen), with: field))
            #expect(sent.map(\.text) == ["Dinner with Sam Lee on sund"])
            #expect(sent.first?.friendIds == ["Sam Lee"])
        }
    }

    /// Break: "On Sunday atay" in the box when nothing was sent and you typed on, as before you've allowed AI.
    @Test func aSendThatWaitsLeavesTheFieldAlone() async throws {
        let chrome = ChromeState()
        chrome.draft = "On sund"
        var asked: [String] = []
        try await open(today(chrome) { asked.append($0.text) }, opening: chrome) { field, screen in
            let send = try await VoiceOver.find("Send", in: screen)
            try await type(in: field) { $0.offer("ay") }
            #expect(press(send, with: field))
            try await Task.sleep(for: .milliseconds(200))
            #expect(asked == ["On sund"])
            #expect(field.text == "On sunday")
            #expect(field.markedTextRange != nil, "Still on offer")
        }
    }

    /// Break: the offered word on a chat card after ✓.
    @Test func aWordIOSOffersIsntKeptOnACard() async throws {
        let chat = Chat()
        try await open(Box(chat: chat, onACard: true)) { field, screen in
            let keep = try await VoiceOver.find("Keep it", in: screen)
            try await type(in: field) {
                $0.insertText("On sund")
                $0.offer("ay")
            }
            #expect(press(keep, with: field))
            #expect(chat.sent == ["On sund"])
        }
    }

    /// Break: a letter still being built, as in Japanese, taken for an offer and left out of the message.
    @Test func aLetterHalfPutTogetherIsSent() async throws {
        let chat = Chat()
        try await open(Box(chat: chat)) { field, screen in
            try await type(in: field) { $0.insertText("Noah ") }
            let send = try await VoiceOver.find("Send", in: screen)
            try await type(in: field) {
                $0.setAttributedMarkedText(NSAttributedString("に"), selectedRange: NSRange(location: 1, length: 0))
            }
            #expect(field.markedTextRange != nil, "Still being built")
            #expect(press(send, with: field))
            #expect(chat.sent == ["Noah に"])
        }
    }

    /// Break: "にほん" gone, neither sent nor in the box, once you'd moved the cursor in front of it.
    @Test func lettersBehindTheCursorArentAnOffer() {
        let field = JapaneseField()
        field.text = "Noah "
        field.setMarkedText("にほん", selectedRange: NSRange())
        #expect(field.selectedRange == NSRange(location: 5, length: 0))
        #expect(field.typedWords == "Noah にほん")
    }

    /// Break: "On sun" still in the box after it's sent, when you typed the last letters of an offered word yourself.
    @Test func wordsLeaveTheBoxOnceSent() async throws {
        let chat = Chat()
        try await open(Box(chat: chat)) { field, screen in
            try await type(in: field) { $0.insertText("On s") }
            for (key, rest) in [("", "un"), ("u", "n"), ("n", "")] {
                try await type(in: field) {
                    $0.offer("")
                    if !key.isEmpty { $0.insertText(key) }
                    if !rest.isEmpty { $0.offer(rest) }
                }
            }
            #expect(field.markedTextRange == nil)
            #expect(press(try await VoiceOver.find("Send", in: screen), with: field))
            #expect(chat.sent == ["On sun"])
            #expect(await eventually { !field.hasText }, "Left in the box: \(field.text ?? "")")
        }
    }

    @Observable final class Chat {
        var draft = ""
        var cursor = NSRange()
        var sent: [String] = []
    }

    /// The box as the chat has it: its words are the store's.
    private struct Box: View {
        @Bindable var chat: Chat
        var onACard = false
        @FocusState private var typing: Bool

        var body: some View {
            ActionBox(
                text: $chat.draft, listening: false, onSoftPage: true, typing: $typing, onSpeak: {},
                onSend: {
                    chat.sent.append(chat.draft)
                    chat.draft = ""
                    chat.cursor = NSRange()
                },
                editing: onACard
                    ? .init(
                        title: "Changing the details", placeholder: "", returnKeeps: false, canKeep: true, cancel: {},
                        keep: { chat.sent.append(chat.draft) }) : nil,
                cursor: onACard ? nil : $chat.cursor)
        }
    }

    private func today(_ chrome: ChromeState, onSend: @escaping (MentionedText) -> Void) -> some View {
        let friends = ["Lee", "Ortiz"].map { (last: String) in
            FriendItem(
                id: "Sam \(last)", name: "Sam", firstName: "Sam", middleName: nil, lastName: last, contactId: nil,
                rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
        }
        return BottomChrome(
            chrome: chrome, speaking: nil, remindersLeft: 2, tray: AnyView(EmptyView()), question: nil,
            friends: friends, photos: ContactPhotos(), onPromise: {}, onReminder: {}, onNote: {}, onSend: onSend,
            onSoon: { _ in })
    }

    /// Shows `screen`, and hands over its field once it's there.
    private func open(
        _ screen: some View, opening chrome: ChromeState? = nil, _ check: (UITextView, UIView) async throws -> Void
    ) async throws {
        try await VoiceOver.onScreen(screen) { view in
            chrome?.boxOpen = true
            #expect(await eventually { Self.field(in: view) != nil })
            let field = try #require(Self.field(in: view))
            field.inputView = UIView()
            try await check(field, view)
        }
    }

    /// One press of a key, and the moment before the next: what comes after it in the same turn is a different case.
    private func type(in field: UITextView, _ key: (UITextView) -> Void) async throws {
        takeKeyboard(field)
        key(field)
        try await Task.sleep(for: .milliseconds(200))
    }

    private func press(_ button: NSObject, with field: UITextView) -> Bool {
        takeKeyboard(field)
        return button.accessibilityActivate()
    }

    /// Other tests' boxes, run beside this one, take the keyboard.
    private func takeKeyboard(_ field: UITextView) {
        field.window?.makeKey()
        field.becomeFirstResponder()
        #expect(field.isFirstResponder)
    }

    private static func field(in view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}

/// Typed in with the Japanese keyboard.
private final class JapaneseField: UITextView {
    override var textInputMode: UITextInputMode? { Japanese() }

    private final class Japanese: UITextInputMode {
        override var primaryLanguage: String? { "ja-JP" }
    }
}

extension UITextView {
    /// iOS puts the rest of a word after the cursor, in grey; "" takes it back, as it does before every key.
    fileprivate func offer(_ rest: String) {
        setAttributedMarkedText(NSAttributedString(string: rest), selectedRange: NSRange())
    }
}

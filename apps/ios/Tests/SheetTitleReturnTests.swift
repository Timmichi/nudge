import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// A new promise's title as Return leaves it.
@MainActor struct SheetTitleReturnTests {
    private struct Card: View {
        @State private var title = "Dinner with everyone from the league"
        @State private var typing = true

        var body: some View {
            NudgeSheet(editableTitle: $title) {
                Button("Mom") {}
            } footer: {
                EmptyView()
            }
            .sheetTitleReturn(.next, typing: $typing) { typing = false }
            .slidesUnderSheetTitle(true)
        }
    }

    /// Return is a line of its own in the field for a moment. Break: "4 left" pushed down onto the first friend's face
    /// by it, on every title of 30 characters or more.
    @Test func whatIsLeftStaysUnderTheWords() async throws {
        try await VoiceOver.onScreen(Card()) { view in
            let left = try await VoiceOver.find("4 characters left", in: view)
            #expect(await eventually { Self.field(in: view) != nil })
            let field = try #require(Self.field(in: view))
            // An empty keyboard: GitHub's Macs lose the real one.
            field.inputView = UIView()
            field.becomeFirstResponder()
            try await Task.sleep(for: .seconds(1))
            // Again, in case it was lost since.
            view.window?.makeKey()
            field.becomeFirstResponder()
            // The sheet hears of it a moment after the field does, and a Return before then doesn't move this card on.
            // The title's pencil is away while the sheet knows.
            try #require(
                await eventually { field.isFirstResponder && !VoiceOver.read(in: view).contains("Edit") },
                "The sheet should know the title has the keyboard")
            let place = left.accessibilityFrame.minY
            field.insertText("\n")
            var lowest = place
            for _ in 0..<60 {
                try await Task.sleep(for: .milliseconds(5))
                lowest = max(lowest, left.accessibilityFrame.minY)
            }
            #expect(await eventually { !field.isFirstResponder }, "Return should have moved on from the title")
            #expect(lowest - place < 1, "It went down \(lowest - place) points")
        }
    }

    private static func field(in view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}

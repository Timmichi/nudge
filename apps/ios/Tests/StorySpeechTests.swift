import Foundation
import Testing

@testable import NudgeUI

/// Spec 019, screen 2: Nudge talks, a letter at a time.
@MainActor struct StorySpeechTests {
    /// Break: Nudge rushes through its sentences, or waits after its last word.
    @Test func itStopsBetweenSentences() {
        let words = Array("Oh, right! I heard you from far away. Hi.")
        func pause(after piece: String) -> Duration {
            let said = String(words).range(of: piece)!.upperBound.utf16Offset(in: String(words))
            return StorySpeech.pause(after: said, of: words)
        }
        #expect(pause(after: "Oh,") < pause(after: "right!"))
        #expect(pause(after: "O") < pause(after: "Oh,"))
        #expect(pause(after: "right!") < pause(after: "away."))
        #expect(pause(after: "Hi.") == .zero)
    }
}

extension NudgeUISnapshotTests {
    /// Break: a button loses its white or its violet, or Nudge's words don't fit their card.
    @Test func storyWords() async throws {
        try await assertSnapshot(StoryWordsStates(), named: "story-words", .light)
    }

    @Test func storySpeech() async throws {
        try await assertSnapshot(StorySpeechStates(), named: "story-speech", .light)
    }
}

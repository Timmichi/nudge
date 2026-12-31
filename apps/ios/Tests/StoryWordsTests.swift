import Testing

@testable import NudgeUI

extension NudgeUISnapshotTests {
    /// Break: the story's words can't be read on the painting.
    @Test func storyWords() async throws {
        try await assertSnapshot(StoryWordsStates(), named: "story-words", .light)
    }

    /// Break: your friend's light loses its face or its glow, or the painting doesn't get lighter towards the morning.
    @Test func storySky() async throws {
        try await assertSnapshot(StorySkyStates(), named: "story-sky", .light)
    }
}

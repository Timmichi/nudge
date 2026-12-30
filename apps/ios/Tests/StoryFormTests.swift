import Testing

@testable import NudgeUI

extension NudgeUISnapshotTests {
    /// Break: a picked answer looks like the others, or an answer's words don't fit its glass.
    @Test func storyForm() async throws {
        try await assertSnapshot(StoryFormStates(), named: "story-form", .light)
    }
}

import Testing

@testable import NudgeUI

/// The done pill that reaches the week's 800 (main spec F7, Tim 2026-12-15): it says what was done and its stars,
/// nothing more; the gold "Full week ★" pill under it says the week is full.
@MainActor struct DoneToastTests {
    // Break: "· week's stars full" back on the done pill, saying the same thing twice next to "Full week ★".
    @Test func thePillThatFillsTheWeekSaysOnlyWhatWasDone() {
        let pill = DoneToast(.friend(.meetUp, "Sam"), stars: 30, weekFull: true) {}
        #expect(pill.first.spoken == "Met up with Sam, 30 stars")
    }
}

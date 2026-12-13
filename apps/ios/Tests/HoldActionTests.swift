import NudgeUI
import Testing

@testable import Nudge

/// The top while a held bubble is over an action (spec F6, frames `UpNext/holding-over` and `UpNext/holding-call-off`).
struct HoldActionTests {
    /// Breaks if a done goes dark like setting aside (step 2 shipped every "Let go" dark), or setting aside turns magenta.
    @Test func doneIsMagentaSettingAsideIsDark() {
        #expect(HoldAction.didIt.letGoStyle == .maroon)
        #expect(HoldAction.showedUp.letGoStyle == .maroon)
        for action in [HoldAction.skip, .notToday, .callOff] { #expect(action.letGoStyle == .ink) }
        #expect(HoldAction.callOff.letGo == "Let go: call it off · counts as broken")
    }
}

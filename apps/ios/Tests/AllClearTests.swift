import Foundation
import Testing

@testable import Nudge

/// The all-clear moment (spec F3, frame `UpNext/all-clear-moment`): it names who heard from you, and plays once a day.
struct AllClearTests {
    /// Breaks if the names lose the frame's wording ("…, Mom and Leo heard from you today.") or a lone friend gets a
    /// stray "and".
    @Test func namesWhoHeardFromYou() {
        #expect(
            AllClearView.heard(["Noah", "Priya", "Mom", "Leo"]) == "Noah, Priya, Mom and Leo heard from you today.")
        #expect(AllClearView.heard(["Noah"]) == "Noah heard from you today.")
        #expect(AllClearView.heard([]) == nil)
    }

    /// Breaks if the moment plays again the same day (an Undo, then clearing again, or reopening the app), or stops
    /// playing on the next day.
    @Test func playsOnceADay() throws {
        let defaults = try #require(UserDefaults(suiteName: "AllClearTests"))
        defaults.removePersistentDomain(forName: "AllClearTests")
        let memory = AllClearMemory(defaults: defaults)
        #expect(memory.firstClear(on: "Tue, Dec 8"))
        #expect(!memory.firstClear(on: "Tue, Dec 8"))
        #expect(memory.firstClear(on: "Wed, Dec 9"))
    }
}

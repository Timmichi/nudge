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

    /// Breaks if the moment plays again the same day once it has played (an Undo, then clearing again, or reopening the
    /// app), or stops playing on the next day or the same date next year.
    @Test func playsOnceADay() throws {
        let defaults = try #require(UserDefaults(suiteName: "AllClearTests"))
        defaults.removePersistentDomain(forName: "AllClearTests")
        let memory = AllClearMemory(defaults: defaults)
        #expect(!memory.played(on: "2026-12-08"))
        memory.remember("2026-12-08")
        #expect(memory.played(on: "2026-12-08"))
        #expect(!memory.played(on: "2026-12-09"))
        #expect(!memory.played(on: "2027-12-08"))
    }
}

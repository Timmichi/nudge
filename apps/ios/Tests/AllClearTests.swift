import Foundation
import Testing

@testable import Nudge

/// The all-clear moment (spec F3) plays once a day.
struct AllClearTests {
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

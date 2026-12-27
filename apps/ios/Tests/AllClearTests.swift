import Foundation
import NudgeUI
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

    /// Breaks if a tap and then the film's own timer both end it, or a tap before the film has started still lets the
    /// start (and its haptic) through.
    @Test func theFilmStartsAndEndsOnceAndNeverStartsAfterATap() {
        var played = FilmCalls()
        let calls = [played.start(), played.start(), played.end(), played.end()]
        #expect(calls == [true, false, true, false])
        var tappedFirst = FilmCalls()
        let tapped = [tappedFirst.end(), tappedFirst.start()]
        #expect(tapped == [true, false])
    }
}

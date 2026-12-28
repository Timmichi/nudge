import NudgeUI
import Testing

@testable import Nudge

/// The all-clear moment's haptic follows its film (spec F3): a hum growing with the bubble, a light tap at the pop, one
/// firm hit as Nudge lands, a tick for each letter. The times are the spec's, to the tenth of a second.
struct DoneHapticsTests {
    /// Breaks if a film's pop or landing moves without its haptic, or another tap becomes as strong as the landing.
    @Test(arguments: [(false, 1.3, 2.4), (true, 1.7, 2.3)])
    func aTapAtThePopAndOneHardHitAtTheLanding(dark: Bool, pop: Double, landing: Double) throws {
        let taps = HapticPattern.allClear(dark: dark).events.filter { $0.duration == nil }
        #expect(abs(try #require(taps.first).time - pop) < 0.06)
        let strongest = try #require(taps.max { $0.intensity < $1.intensity })
        #expect(strongest.intensity == 1)
        #expect(abs(strongest.time - landing) < 0.06)
        #expect(taps.filter { $0.intensity >= 0.6 }.count == 1)
        // "All clear" has eight letters, one tick each, after the landing.
        let ticks = taps.filter { $0.time > strongest.time }
        #expect(ticks.count == 8)
    }

    /// Breaks if the hum stops growing, runs into the pop, or leaves what follows quieter than it should be.
    @Test(arguments: [false, true]) func aHumThatGrowsWithTheBubble(dark: Bool) throws {
        let pattern = HapticPattern.allClear(dark: dark)
        let hum = try #require(pattern.events.first { $0.duration != nil })
        let pop = try #require(pattern.events.first { $0.duration == nil })
        #expect(hum.time == 0)
        #expect(hum.duration == 1)
        let grows = try #require(pattern.ramps.first { $0.time == 0 })
        #expect(grows.points.last!.value > grows.points.first!.value)
        let after = try #require(pattern.ramps.last)
        #expect(after.time > 1 && after.time <= pop.time)
        #expect(after.points.map(\.value) == [1])
    }

    /// Breaks if Reduce Motion, which has no film, gets the film's beats: only the landing plays, at once.
    @Test func onlyTheLandingWithReduceMotion() {
        let taps = HapticPattern.allClearStill.events.filter { $0.duration == nil }
        #expect(taps.map(\.time) == [0])
        #expect(taps.map(\.intensity) == [1])
    }
}

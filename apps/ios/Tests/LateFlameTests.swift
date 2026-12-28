import Testing

@testable import NudgeUI

/// How the flame burns while someone is late (spec 008, "Screens").
struct LateFlameTests {
    // Break: a late flame that's grey, or a second late day that looks no worse than the first.
    @Test func eachLateDayBurnsLowerAndPalerButNeverGrey() {
        let days = [0.0, 1, 2].map { LateFlame(daysLate: $0) }
        for look in [\LateFlame.size, \.colour, \.opacity, \.glow, \.number] {
            #expect(days[0][keyPath: look] == 1)
            #expect(days[1][keyPath: look] < days[0][keyPath: look])
            #expect(days[2][keyPath: look] < days[1][keyPath: look])
        }
        // The palest it gets, as it gutters on the last day.
        #expect(days[2].colour - 0.12 > 0.3)
    }

    // Break: a healthy flame that flickers as if it were going out, or a late one that never does.
    @Test func onlyALateFlameGutters() {
        let moments = stride(from: 0.0, to: 2.3, by: 0.05)
        func lowest(_ daysLate: Double) -> Double {
            moments.map { LateFlame(daysLate: daysLate).gutter(at: $0) }.max() ?? 0
        }
        #expect(lowest(0) == 0)
        #expect(lowest(1) > 0.4)
        #expect(lowest(2) > lowest(1))
    }

    // Break: a flame shown to someone away a week shrinking to nothing.
    @Test func itBurnsNoLowerAfterTheSecondDay() {
        #expect(LateFlame(daysLate: 7).size == LateFlame(daysLate: 2).size)
        #expect(LateFlame(daysLate: 7).opacity == LateFlame(daysLate: 2).opacity)
    }
}

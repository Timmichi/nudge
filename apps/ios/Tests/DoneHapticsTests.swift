import Testing

@testable import Nudge

/// The all-clear moment's haptic follows the moment (spec F3): taps while the faces bloom, a swell while they collapse,
/// one hard hit at the blink.
struct DoneHapticsTests {
    private let pattern = HapticPattern.allClear
    private var taps: [HapticPattern.Event] { pattern.events.filter { $0.duration == nil } }

    /// Breaks if the bloom's taps drift out of the bloom (0 to 1.2 s), stop rising, or lose their ~90 ms spacing.
    @Test func fourRisingTapsDuringTheBloom() {
        let bloom = taps.filter { $0.time < 1.2 }
        #expect(bloom.count == 4)
        for (a, b) in zip(bloom, bloom.dropFirst()) {
            #expect(abs((b.time - a.time) - 0.09) < 0.001)
            #expect(b.intensity > a.intensity)
        }
    }

    /// Breaks if the swell no longer covers the collapse (1.6 to 1.95 s) or stops building toward the blink.
    @Test func aSwellThroughTheCollapse() {
        let swell = pattern.events.first { $0.duration != nil && abs($0.time - 1.6) < 0.001 }
        #expect(swell.map { abs($0.time + $0.duration! - 1.95) < 0.001 } == true)
        let ramp = pattern.ramps.first { $0.control == .intensity && abs($0.time - 1.6) < 0.001 }
        #expect(ramp.map { $0.points.last!.value > $0.points.first!.value } == true)
    }

    /// Breaks if the blink's hit moves off 1.95 s or softens: it's the moment's one full-strength, sharp tap.
    @Test func oneHardHitAtTheBlink() {
        let blink = taps.filter { abs($0.time - 1.95) < 0.001 }
        #expect(blink.count == 1)
        #expect(blink.first?.intensity == 1)
        #expect(blink.first?.sharpness == 0.8)
        #expect(taps.allSatisfy { $0.time == 1.95 || $0.intensity < 1 })
    }
}

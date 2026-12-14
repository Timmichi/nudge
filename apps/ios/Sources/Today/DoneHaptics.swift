import CoreHaptics
import NudgeUI

/// A haptic pattern as plain numbers, so a test can read it: taps, hums, and how a hum's strength or sharpness changes
/// over time. The patterns are the motion prototype's (spec F3 and F7), with its numbers in `NudgeMotion`.
struct HapticPattern: Equatable {
    struct Event: Equatable {
        /// Seconds from the pattern's start.
        var time: Double
        /// 0 to 1.
        var intensity: Double
        var sharpness: Double
        /// A hum's length in seconds; nil for a tap.
        var duration: Double?
    }

    /// A change in the hums' strength (or sharpness) from `time`: each point is seconds after `time` and a multiplier.
    struct Ramp: Equatable {
        enum Control { case intensity, sharpness }
        var control: Control = .intensity
        var time: Double
        var points: [Point]
    }

    struct Point: Equatable {
        var time: Double
        var value: Double
    }

    var events: [Event]
    var ramps: [Ramp] = []

    private static func tap(_ time: Double, _ intensity: Double, _ sharpness: Double) -> Event {
        Event(time: time, intensity: intensity, sharpness: sharpness)
    }

    private static func hum(_ time: Double, _ duration: Double, _ intensity: Double, _ sharpness: Double) -> Event {
        Event(time: time, intensity: intensity, sharpness: sharpness, duration: duration)
    }

    /// Did it: three rising taps, then a short rumble that fades out.
    static let didIt = HapticPattern(
        events: [tap(0, 0.55, 0.4), tap(0.07, 0.75, 0.55), tap(0.14, 1, 0.75), hum(0.14, 0.25, 0.7, 0.25)],
        ramps: [Ramp(time: 0.14, points: [Point(time: 0, value: 1), Point(time: 0.25, value: 0)])])

    /// A held bubble coming over an action, a day swipe crossing the line that changes day, and the day changing: a
    /// crisp click, like it snaps into place (the prototype's `overDrop`).
    static let click = HapticPattern(events: [tap(0, NudgeMotion.Hold.overHaptic, 0.85)])

    /// Leaving an action again, a day swipe turned back before the line, and tapping a bubble open: a much lighter tick
    /// (the prototype's `offDrop`).
    static let tick = HapticPattern(events: [tap(0, NudgeMotion.Hold.offHaptic, 0.6)])

    /// Picking a bubble up: a firm thunk with a tiny rumble under it.
    static let lift = HapticPattern(
        events: [
            tap(0, NudgeMotion.Hold.liftHaptic, 0.4), hum(0.01, 0.06, NudgeMotion.Hold.liftHaptic * 0.4, 0.15),
        ])

    /// Set aside (Skip, Not today, Call it off), or a drop on Promise as the bubble goes home: one soft, low tap.
    static let setAside = HapticPattern(events: [tap(0, NudgeMotion.Hold.setAsideHaptic, 0.2)])

    /// Scrolling the strip of bubbles past an end: a soft, low knock.
    static let bump = HapticPattern(events: [tap(0, 0.3, 0.15)])

    /// A star landing in the stars chip: each a little stronger than the one before.
    static func starLanded(_ index: Int) -> HapticPattern {
        HapticPattern(events: [tap(0, 0.35 + 0.06 * Double(min(index, 8)), 0.8)])
    }

    /// Kept your word, the second beat: two firm taps, then a sparkle of light, crisp ticks.
    static let keptYourWord = HapticPattern(
        events: [tap(0, NudgeMotion.Done.bonusHaptic, 0.6), tap(0.08, NudgeMotion.Done.bonusHaptic, 0.6)]
            + (0..<6).map { tap(0.2 + Double($0) * 0.035, 0.35, 1) })

    /// The all-clear moment (spec F3): rising taps as the faces bloom, a low hum as they gather, a shaking swell that
    /// tightens as they collapse, one hard hit at the blink, and a soft landing as the words settle.
    static var allClear: HapticPattern {
        typealias A = NudgeMotion.AllClear
        var events = (0..<4).map { i in
            tap(0.15 + Double(i) * A.tapSpacing, A.tapStart + (A.tapEnd - A.tapStart) * Double(i) / 3, A.tapSharpness)
        }
        let gather = A.collapse - A.gather
        let collapse = A.blink - A.collapse
        events.append(hum(A.gather, gather, 1, 0.1))
        events.append(hum(A.collapse, collapse, 1, 0.3))
        // The shake: ticks 30 ms apart, harder and sharper as the faces close in.
        let ticks = Int(collapse / 0.03)
        events += (0..<ticks).map { i in
            let k = Double(i) / Double(max(ticks - 1, 1))
            return tap(A.collapse + Double(i) * 0.03, 0.3 + 0.6 * k, 0.5 + 0.5 * k)
        }
        events.append(tap(A.blink, A.blinkIntensity, A.blinkSharpness))
        events.append(hum(A.blink, 0.12, 1, 0.6))
        events.append(tap(A.settle, 0.45, 0.2))
        return HapticPattern(
            events: events,
            ramps: [
                Ramp(time: A.gather, points: [Point(time: 0, value: 0.1), Point(time: gather, value: A.swellFrom)]),
                Ramp(
                    time: A.collapse,
                    points: [Point(time: 0, value: A.swellFrom), Point(time: collapse, value: A.swellTo)]),
                Ramp(
                    control: .sharpness, time: A.collapse,
                    points: [Point(time: 0, value: -0.2), Point(time: collapse, value: 0.5)]),
                Ramp(time: A.blink, points: [Point(time: 0, value: 1), Point(time: 0.12, value: 0)]),
            ])
    }
}

/// Plays Today's `HapticPattern`s through Core Haptics, as the motion prototype does, so every moment mixes crisp taps
/// with short rumbles. Silent where the phone has no haptics (the simulator), and when one can't play: a moment must
/// make sense without it (spec F3).
@MainActor final class DoneHaptics {
    static let shared = DoneHaptics()
    private let engine: CHHapticEngine?

    private init() {
        engine =
            CHHapticEngine.capabilitiesForHardware().supportsHaptics ? try? CHHapticEngine() : nil
        // Kept running, as in the prototype, so a tap while dragging plays at once rather than after the engine wakes;
        // started again if the system resets it.
        engine?.isAutoShutdownEnabled = false
        // Called on Core Haptics' own queue, so not on the main actor.
        engine?.resetHandler = { @Sendable [weak self] in
            Task { @MainActor in try? self?.engine?.start() }
        }
        try? engine?.start()
    }

    /// Starts the engine in the background ahead of a haptic due any moment (a day swipe nearing its line), so that one
    /// plays at once rather than waiting on an engine that shut down while idle, mid-gesture.
    func prepare() {
        engine?.start { _ in }
    }

    /// Returns what's playing, so a moment called off part way can stop it (nil when silent).
    @discardableResult
    func play(_ pattern: HapticPattern) -> CHHapticPatternPlayer? {
        guard let engine, let built = try? Self.build(pattern) else { return nil }
        do {
            let player = try engine.makePlayer(with: built)
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
            return player
        } catch { return nil }
    }

    private static func build(_ pattern: HapticPattern) throws -> CHHapticPattern {
        let value = { (id: CHHapticEvent.ParameterID, v: Double) in
            CHHapticEventParameter(parameterID: id, value: Float(min(max(v, 0), 1)))
        }
        let events = pattern.events.map { e in
            CHHapticEvent(
                eventType: e.duration == nil ? .hapticTransient : .hapticContinuous,
                parameters: [value(.hapticIntensity, e.intensity), value(.hapticSharpness, e.sharpness)],
                relativeTime: e.time, duration: e.duration ?? 0)
        }
        let curves = pattern.ramps.map { r in
            CHHapticParameterCurve(
                parameterID: r.control == .intensity ? .hapticIntensityControl : .hapticSharpnessControl,
                controlPoints: r.points.map { .init(relativeTime: $0.time, value: Float($0.value)) },
                relativeTime: r.time)
        }
        return try CHHapticPattern(events: events, parameterCurves: curves)
    }
}

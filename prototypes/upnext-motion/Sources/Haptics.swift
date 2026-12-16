import CoreHaptics
import UIKit

/// Haptics for the prototype, all through Core Haptics so every moment mixes crisp taps with short rumbles.
/// `Tuning.hapticStrength` scales everything. On a device without haptics (the simulator) it is silent.
@MainActor final class Haptics {
    static let shared = Haptics()
    private var engine: CHHapticEngine?

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = false
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    // MARK: Moments

    /// Picking a bubble up: a firm thunk with a tiny rumble under it.
    func lift(_ t: Tuning) {
        play(t, [tap(0, t.liftHaptic, 0.4), buzz(0.01, 0.06, t.liftHaptic * 0.4, 0.15)])
    }

    /// Passing over a drop: a crisp click, like it snaps into place.
    func overDrop(_ t: Tuning) {
        play(t, [tap(0, t.hoverHaptic, 0.85)])
    }

    /// A neighbour bumped by the held bubble: a soft, low knock.
    func bump(_ t: Tuning) {
        play(t, [tap(0, 0.3, 0.15)])
    }

    /// Leaving a drop again: a much lighter tick.
    func offDrop(_ t: Tuning) {
        play(t, [tap(0, 0.3, 0.6)])
    }

    /// Did it: three rising taps, then a short rumble that fades out.
    func didIt(_ t: Tuning) {
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                          controlPoints: [point(0, 1), point(0.25, 0)], relativeTime: 0.14)
        play(t, [tap(0, 0.55, 0.4), tap(0.07, 0.75, 0.55), tap(0.14, 1.0, 0.75), buzz(0.14, 0.25, 0.7, 0.25)], curves: [fade])
    }

    /// Set aside (dismiss, not today): one soft, low tap.
    func setAside(_ t: Tuning) {
        play(t, [tap(0, 0.45, 0.2)])
    }

    /// Spin: a crisp detent tick each time the next bubble turns to the front.
    func spinTick(_ t: Tuning) {
        play(t, [tap(0, 0.55, 0.9)])
    }

    /// A star landing in the star count.
    func starLand(_ t: Tuning, _ index: Int) {
        play(t, [tap(0, 0.35 + 0.06 * Double(min(index, 8)), 0.8)])
    }

    /// Kept your word, second beat: two firm taps, then a sparkle of light, crisp ticks.
    func keptBonus(_ t: Tuning) {
        var events = [tap(0, t.bonusHaptic, 0.6), tap(0.08, t.bonusHaptic, 0.6)]
        for i in 0..<6 { events.append(tap(0.2 + Double(i) * 0.035, 0.35, 1.0)) }
        play(t, events)
    }

    /// All clear (F3), with anticipation:
    /// bloom: rising taps; gather: a low hum building; collapse: a shaking rumble that tightens;
    /// blink: one hard hit; settle: a soft landing.
    func allClear(_ t: Tuning) {
        let s = t.allClearSpeed
        var events: [CHHapticEvent] = []
        var curves: [CHHapticParameterCurve] = []

        for i in 0..<4 {
            let k = Double(i) / 3
            events.append(tap((0.15 + Double(i) * t.tapSpacing) / s, t.tapStart + (t.tapEnd - t.tapStart) * k, t.tapSharpness))
        }

        let gatherStart = 1.2 / s, gatherLength = 0.4 / s
        events.append(buzz(gatherStart, gatherLength, 1, 0.1))
        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                             controlPoints: [point(0, 0.1), point(gatherLength, t.swellFrom)], relativeTime: gatherStart))

        let collapseStart = 1.6 / s, collapseLength = 0.35 / s
        events.append(buzz(collapseStart, collapseLength, 1, 0.3))
        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                             controlPoints: [point(0, t.swellFrom), point(collapseLength, t.swellTo)], relativeTime: collapseStart))
        curves.append(CHHapticParameterCurve(parameterID: .hapticSharpnessControl,
                                             controlPoints: [point(0, -0.2), point(collapseLength, 0.5)], relativeTime: collapseStart))
        let ticks = Int(collapseLength / 0.03)
        for i in 0..<ticks {
            let k = Double(i) / Double(max(ticks - 1, 1))
            events.append(tap(collapseStart + Double(i) * 0.03, 0.3 + 0.6 * k * t.shake, 0.5 + 0.5 * k))
        }

        let blink = 1.95 / s
        events.append(tap(blink, t.blinkIntensity, t.blinkSharpness))
        events.append(buzz(blink, 0.12 / s, 1, 0.6))
        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                             controlPoints: [point(0, 1), point(0.12 / s, 0)], relativeTime: blink))

        events.append(tap(2.2 / s, 0.45, 0.2))
        play(t, events, curves: curves)
    }

    /// The streak changing: a fire rumble. A low, soft swell with small random crackles over it, then one
    /// thump when the flame hops. A new day is short; saved tonight is fuller; a milestone is longer and
    /// deeper, with a bigger crackle and a hard hit as the flame grows.
    func streak(_ t: Tuning, milestone: Bool, saved: Bool) {
        let length = milestone ? 1.1 : saved ? 0.7 : 0.45
        let peak = milestone ? 1.0 : saved ? 0.75 : 0.55
        var events = [buzz(0, length, 1, 0.05)]
        let curves = [CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                             controlPoints: [point(0, 0.15), point(length * 0.7, peak), point(length, 0.1)], relativeTime: 0)]
        // Crackles: light, sharp, uneven, thicker as the swell rises.
        var time = 0.04
        var seed = 0.37
        while time < length {
            seed = (seed * 9301 + 49297).truncatingRemainder(dividingBy: 233280) / 233280
            events.append(tap(time, 0.2 + 0.5 * (time / length) * peak, 0.7 + 0.3 * seed))
            time += 0.03 + 0.07 * seed
        }
        events.append(tap(length * 0.72, milestone ? 1.0 : 0.8, milestone ? 0.5 : 0.35))
        if milestone {
            events.append(buzz(length * 0.72, 0.25, 1, 0.3))
            events.append(tap(length * 0.72 + 0.12, 0.7, 0.8))
        }
        play(t, events, curves: curves)
    }

    /// The flame landing back in the chip after the full-screen moment: one soft, round thunk.
    func streakLand(_ t: Tuning) {
        play(t, [tap(0, 0.55, 0.3), buzz(0.01, 0.08, 0.3, 0.1)])
    }

    /// The month ring drawing itself round the flame: fine ticks that follow the glint, then a bright click.
    func ringArrives(_ t: Tuning) {
        var events: [CHHapticEvent] = []
        for i in 0..<10 { events.append(tap(Double(i) * 0.1, 0.18 + 0.03 * Double(i), 0.95)) }
        events.append(tap(1.05, 0.8, 0.9))
        events.append(tap(1.12, 0.4, 1.0))
        play(t, events)
    }

    /// A streak ending: no crackle, no hit. A soft, low swell that fades to nothing as the flame goes out.
    func streakOut(_ t: Tuning) {
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                           controlPoints: [point(0, 0.35), point(0.25, 0.45), point(1.1, 0)], relativeTime: 0)
        play(t, [buzz(0, 1.1, 1, 0.02), tap(0, 0.35, 0.15)], curves: [curve])
    }

    /// Start again: a spark catches. Two quick, light strikes and a small warm rumble.
    func streakRelight(_ t: Tuning) {
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl,
                                           controlPoints: [point(0, 0.2), point(0.15, 0.6), point(0.4, 0)], relativeTime: 0.12)
        play(t, [tap(0, 0.5, 1.0), tap(0.07, 0.65, 0.9), buzz(0.12, 0.4, 1, 0.2), tap(0.22, 0.3, 0.8), tap(0.3, 0.25, 0.8)],
             curves: [curve])
    }

    // MARK: Building blocks

    private func tap(_ time: Double, _ intensity: Double, _ sharpness: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient,
                      parameters: [param(.hapticIntensity, intensity), param(.hapticSharpness, sharpness)],
                      relativeTime: time)
    }

    private func buzz(_ time: Double, _ duration: Double, _ intensity: Double, _ sharpness: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous,
                      parameters: [param(.hapticIntensity, intensity), param(.hapticSharpness, sharpness)],
                      relativeTime: time, duration: duration)
    }

    private func param(_ id: CHHapticEvent.ParameterID, _ value: Double) -> CHHapticEventParameter {
        CHHapticEventParameter(parameterID: id, value: Float(min(max(value, 0), 1)))
    }

    private func point(_ time: Double, _ value: Double) -> CHHapticParameterCurve.ControlPoint {
        CHHapticParameterCurve.ControlPoint(relativeTime: time, value: Float(value))
    }

    /// Plays a pattern, scaled by the overall strength (the strength can push quiet events up, never above 1).
    private func play(_ t: Tuning, _ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        guard let engine else { return }
        let scaled = events.map { e -> CHHapticEvent in
            let params = e.eventParameters.map { p in
                p.parameterID == .hapticIntensity ? param(.hapticIntensity, Double(p.value) * t.hapticStrength) : p
            }
            return CHHapticEvent(eventType: e.type, parameters: params, relativeTime: e.relativeTime, duration: e.duration)
        }
        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: scaled, parameterCurves: curves)
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            print("Haptics failed: \(error)")
        }
    }
}

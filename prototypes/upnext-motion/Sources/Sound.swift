import AVFoundation

/// Small synthesized sounds, made once at launch (no audio files), played in time with the haptics.
@MainActor final class Sound {
    static let shared = Sound()

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    private init() {
        for _ in 0..<12 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        buildSounds()
        setPlaysOnSilent(true)
    }

    /// The prototype plays even with the silent switch on, so a muted phone doesn't hide the sound.
    func setPlaysOnSilent(_ on: Bool) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(on ? .playback : .ambient, options: [.mixWithOthers])
        try? session.setActive(true)
        if !engine.isRunning { try? engine.start() }
    }

    func setVolume(_ v: Double) { engine.mainMixerNode.outputVolume = Float(v) }

    // MARK: Moments

    func lift() { play("pop") }
    func overDrop() { play("tick") }
    func didIt() { play("chime1"); play("chime2", after: 0.09) }
    func setAside() { play("whoomp") }
    func spinTick() { play("wood") }
    func starLand(_ index: Int) { play("land\(min(index, 7))") }
    /// Completing reminders one after another climbs a scale, like Clear's chimes.
    func reminderDone(_ step: Int) { play("rem\(min(step, 7))"); play("spark\(min(step, 5))", after: 0.06) }
    func reminderDelete() { play("whoomp") }
    /// The streak changing: a soft whoosh of flame with wood crackles over it; a milestone is longer and
    /// deeper.
    func streak(milestone: Bool, saved: Bool) {
        play(milestone ? "fireBig" : "fire")
        let length = milestone ? 1.1 : saved ? 0.7 : 0.45
        var t = 0.03
        var seed = 0.61
        while t < length {
            seed = (seed * 9301 + 49297).truncatingRemainder(dividingBy: 233280) / 233280
            play("crackle\(Int(seed * 4))", after: t)
            t += 0.035 + 0.09 * seed
        }
        // A milestone ends on a low whoomp of flame, not a chime (founder: the ding sounded corny).
        if milestone { play("whoomp", after: length * 0.72) }
    }
    /// A streak ending: a soft hiss as the flame goes out, then a low, quiet breath. No chime.
    func streakOut() {
        play("hiss")
        play("whoompLow", after: 0.25)
    }
    /// Start again: a match strike and a few crackles as a small flame catches.
    func streakRelight() {
        play("strike")
        for (i, d) in [0.12, 0.18, 0.27, 0.33].enumerated() { play("crackle\(i)", after: d) }
        play("fire", after: 0.1)
    }
    /// The month ring arriving: small rising sparkles round the ring.
    func ringArrives() {
        for i in 0..<6 { play("spark\(i)", after: Double(i) * 0.17) }
    }
    func bonus() {
        play("chime2")
        for i in 0..<6 { play("spark\(i)", after: 0.18 + Double(i) * 0.045) }
    }
    func allClear(speed s: Double) {
        for i in 0..<4 { play("bloom\(i)", after: (0.15 + Double(i) * 0.09) / s) }
        play("hum", after: 1.2 / s)
        play("rise", after: 1.6 / s)
        play("blink", after: 1.95 / s)
        for i in 0..<5 { play("spark\(i)", after: (2.0 + Double(i) * 0.05) / s) }
        play("settle", after: 2.2 / s)
    }

    // MARK: Playing

    private func play(_ name: String, after delay: Double = 0) {
        guard let buffer = buffers[name] else { return }
        if !engine.isRunning { try? engine.start() }
        let player = players[next]
        next = (next + 1) % players.count
        let when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: max(delay, 0.005)))
        player.scheduleBuffer(buffer, at: when, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    // MARK: Synthesis

    private func buildSounds() {
        let note = { (n: Double) in 440 * pow(2, (n - 69) / 12) }  // MIDI note to Hz
        buffers["pop"] = synth(0.09, [(1, 0.5), (2, 0.15)], base: 520, sweep: 1.6, attack: 0.002, decay: 0.03, gain: 0.35)
        buffers["tick"] = synth(0.03, [(1, 0.6), (3, 0.2)], base: 2200, decay: 0.008, gain: 0.3)
        buffers["wood"] = synth(0.035, [(1, 0.5), (2.7, 0.3)], base: 900, decay: 0.01, noise: 0.25, gain: 0.25)
        buffers["whoomp"] = synth(0.16, [(1, 0.6), (2, 0.1)], base: 300, sweep: 0.6, decay: 0.06, gain: 0.35)
        buffers["chime1"] = bell(note(88), length: 0.55, gain: 0.32)   // E6
        buffers["chime2"] = bell(note(95), length: 0.8, gain: 0.3)     // B6
        for (i, n) in [79.0, 83, 86, 88, 91, 93, 95, 98].enumerated() {
            buffers["land\(i)"] = bell(note(n), length: 0.25, gain: 0.18)
        }
        for (i, n) in [76.0, 79, 81, 84, 86, 88, 91, 93].enumerated() {   // E5 pentatonic, rising
            buffers["rem\(i)"] = bell(note(n), length: 0.45, gain: 0.28)
        }
        for (i, n) in [96.0, 100, 103, 108, 112, 115].enumerated() {
            buffers["spark\(i)"] = bell(note(n), length: 0.3, gain: 0.12)
        }
        for (i, n) in [72.0, 76, 79, 84].enumerated() {
            buffers["bloom\(i)"] = bell(note(n), length: 0.5, gain: 0.22)
        }
        // Fire: filtered-sounding noise with a slow rise and fall, and short dry crackles at a few pitches.
        buffers["fire"] = synth(0.6, [(1, 0.25), (1.5, 0.12)], base: 70, sweep: 1.8, attack: 0.12, decay: 0.3, noise: 0.22, gain: 0.32)
        buffers["fireBig"] = synth(1.2, [(1, 0.3), (1.5, 0.15), (2, 0.08)], base: 60, sweep: 2.4, attack: 0.25, decay: 0.6, noise: 0.26, gain: 0.38)
        for (i, f) in [1400.0, 1900.0, 2600.0, 3300.0].enumerated() {
            buffers["crackle\(i)"] = synth(0.018, [(1, 0.3)], base: f, decay: 0.004, noise: 0.9, gain: 0.22)
        }
        buffers["hiss"] = synth(1.0, [(1, 0.05)], base: 90, sweep: 0.5, attack: 0.05, decay: 0.35, noise: 0.35, gain: 0.18)
        buffers["whoompLow"] = synth(0.5, [(1, 0.6), (2, 0.08)], base: 150, sweep: 0.55, attack: 0.04, decay: 0.18, gain: 0.3)
        buffers["strike"] = synth(0.12, [(1, 0.2)], base: 2400, sweep: 0.5, attack: 0.002, decay: 0.03, noise: 0.8, gain: 0.25)
        buffers["hum"] = synth(0.45, [(1, 0.5), (2, 0.2), (3, 0.1)], base: 110, sweep: 2.0, attack: 0.25, decay: 0.6, gain: 0.3)
        buffers["rise"] = synth(0.36, [(1, 0.3), (1.5, 0.2)], base: 220, sweep: 5, attack: 0.3, decay: 1.0, noise: 0.35, gain: 0.3)
        buffers["blink"] = chord([note(84), note(88), note(91), note(96)], length: 1.2, gain: 0.3)
        buffers["settle"] = chord([note(72), note(79)], length: 0.9, gain: 0.12)
    }

    private func bell(_ f: Double, length: Double, gain: Double) -> AVAudioPCMBuffer {
        synth(length, [(1, 1), (2.01, 0.35), (3.02, 0.15), (4.2, 0.08)], base: f, attack: 0.002, decay: length / 4, gain: gain)
    }

    private func chord(_ notes: [Double], length: Double, gain: Double) -> AVAudioPCMBuffer {
        let parts = notes.flatMap { f in [(f / notes[0], 1.0), (2.01 * f / notes[0], 0.3)] }
        return synth(length, parts, base: notes[0], attack: 0.004, decay: length / 3.5, gain: gain / Double(notes.count) * 2)
    }

    /// Sum of sine partials (ratio to `base`, amplitude) with an attack, an exponential decay,
    /// an optional pitch sweep (end/start ratio) and some noise.
    private func synth(_ length: Double, _ partials: [(Double, Double)], base: Double, sweep: Double = 1,
                       attack: Double = 0.002, decay: Double, noise: Double = 0, gain: Double) -> AVAudioPCMBuffer {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(length * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var phases = [Double](repeating: 0, count: partials.count)
        let fadeOut = min(0.01, length / 4)
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let freq = base * (1 + (sweep - 1) * t / length)
            var s = 0.0
            for (k, p) in partials.enumerated() {
                phases[k] += 2 * .pi * freq * p.0 / rate
                s += p.1 * sin(phases[k])
            }
            if noise > 0 { s += noise * Double.random(in: -1...1) }
            let env = min(1, t / attack) * exp(-t / decay) * min(1, (length - t) / fadeOut)
            out[i] = Float(s * env * gain)
        }
        return buffer
    }
}

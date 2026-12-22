import AVFoundation

/// The reminder tray's sounds, the motion prototype's (`Sound.swift`), made once from sine tones with no audio files: a
/// bell for a tick that climbs a scale when you tick several in a row, with a sparkle over it; a crisp tick as a swipe
/// crosses the line; a soft low whoomp for a delete. They follow the silent switch and play over your music without
/// stopping it (the `.ambient` audio category). Silent when they can't play: a moment must make sense without them.
@MainActor final class ReminderSound {
    static let shared = ReminderSound()

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private let format: AVAudioFormat?
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    /// Pauses the engine once the tray has been quiet a moment, so it isn't kept running for nothing.
    private var rest: Task<Void, Never>?

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        guard let format else { return }
        // A few at once, so a bell and its sparkle overlap.
        for _ in 0..<4 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        let note = { (n: Double) in 440 * pow(2, (n - 69) / 12) }  // MIDI note to Hz
        buffers["tick"] = synth(0.03, [(1, 0.6), (3, 0.2)], base: 2200, decay: 0.008, gain: 0.3)
        buffers["whoomp"] = synth(0.16, [(1, 0.6), (2, 0.1)], base: 300, sweep: 0.6, decay: 0.06, gain: 0.35)
        // E5 pentatonic, rising.
        for (i, n) in [76.0, 79, 81, 84, 86, 88, 91, 93].enumerated() {
            buffers["rem\(i)"] = bell(note(n), length: 0.45, gain: 0.28)
        }
        for (i, n) in [96.0, 100, 103, 108, 112, 115].enumerated() {
            buffers["spark\(i)"] = bell(note(n), length: 0.3, gain: 0.12)
        }
    }

    /// Ticked: the bell for this `step` of the climb (0 to 7), and a sparkle just after it.
    func ticked(step: Int) {
        play("rem\(min(step, 7))")
        play("spark\(min(step, 5))", after: 0.06)
    }

    /// A swipe crossed the line.
    func crossedLine() { play("tick") }

    func deleted() { play("whoomp") }

    private func play(_ name: String, after delay: Double = 0) {
        guard let buffer = buffers[name], !players.isEmpty, start() else { return }
        let player = players[next]
        next = (next + 1) % players.count
        let when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: max(delay, 0.005)))
        player.scheduleBuffer(buffer, at: when, options: [])
        if !player.isPlaying { player.play() }
        rest?.cancel()
        rest = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            engine.pause()
        }
    }

    /// The `.ambient` category (speech's `.record` is put back to it when listening stops), then the engine. Not while
    /// speech is listening: changing the category would stop it.
    private func start() -> Bool {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .record else { return false }
        do {
            if session.category != .ambient { try session.setCategory(.ambient) }
            if !engine.isRunning { try engine.start() }
            return true
        } catch {
            return false
        }
    }

    private func bell(_ f: Double, length: Double, gain: Double) -> AVAudioPCMBuffer? {
        synth(length, [(1, 1), (2.01, 0.35), (3.02, 0.15), (4.2, 0.08)], base: f, decay: length / 4, gain: gain)
    }

    /// Sine partials (ratio to `base`, loudness) with a 2 ms attack, an exponential decay and a pitch sweep (end over
    /// start), as the prototype makes them.
    private func synth(
        _ length: Double, _ partials: [(Double, Double)], base: Double, sweep: Double = 1, decay: Double, gain: Double
    ) -> AVAudioPCMBuffer? {
        guard let format else { return nil }
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(length * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
            let out = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        var phases = [Double](repeating: 0, count: partials.count)
        let attack = 0.002
        let fadeOut = min(0.01, length / 4)
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let freq = base * (1 + (sweep - 1) * t / length)
            var sample = 0.0
            for (k, partial) in partials.enumerated() {
                phases[k] += 2 * .pi * freq * partial.0 / rate
                sample += partial.1 * sin(phases[k])
            }
            let envelope = min(1, t / attack) * exp(-t / decay) * min(1, (length - t) / fadeOut)
            out[i] = Float(sample * envelope * gain)
        }
        return buffer
    }
}

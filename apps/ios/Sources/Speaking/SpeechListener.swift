import AVFoundation
import Speech
import UIKit

/// Apple's speech-to-text on the phone (spec 010, "Speaking": SpeechAnalyzer, free, the audio never leaves the phone).
/// It's a system framework, not an AI service, so "never call an AI model from the phone" still holds. The first time
/// in a language, iOS may download its speech model.
@MainActor final class SpeechListener: Listening {
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var collecting: Task<String, Never>?
    /// A call, Siri or the app going to the background: something else has the microphone.
    private var watching: [any NSObjectProtocol] = []

    func start(level: @escaping @MainActor (CGFloat) -> Void, interrupted: @escaping @MainActor () -> Void)
        async throws
    {
        guard await AVAudioApplication.requestRecordPermission() else { throw ListeningProblem.noMicrophone }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw ListeningProblem.language
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw ListeningProblem.language
        }
        // Anything that fails from here on leaves nothing running: no microphone, no audio session, no analyzer
        // (from /code-review).
        do {
            try await listen(with: transcriber, in: format, level: level)
        } catch {
            await cancel()
            throw error
        }
        watch(interrupted)
    }

    private func listen(
        with transcriber: SpeechTranscriber, in format: AVAudioFormat, level: @escaping @MainActor (CGFloat) -> Void
    ) async throws {
        // .record silences other sound while you talk; .duckOthers isn't allowed with it (from /code-review).
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let engine = AVAudioEngine()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.engine = engine
        self.analyzer = analyzer
        self.input = input
        collecting = Task {
            var words: [String] = []
            do {
                for try await result in transcriber.results { words.append(String(result.text.characters)) }
            } catch {}
            return words.joined(separator: " ")
        }

        let heard = engine.inputNode.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: heard, to: format) else { throw ListeningProblem.language }
        engine.inputNode.installTap(
            onBus: 0, bufferSize: 4096, format: heard,
            block: Self.tap(Converter(converter, to: format), input: input, level: level))
        try await analyzer.start(inputSequence: stream)
        engine.prepare()
        try engine.start()
    }

    /// Calls `interrupted` once when a call or Siri takes the microphone, or the app goes to the background.
    private func watch(_ interrupted: @escaping @MainActor () -> Void) {
        let center = NotificationCenter.default
        let began = center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { interrupted() }
        }
        let away = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { interrupted() }
        }
        watching = [began, away]
    }

    func finish() async -> String {
        stopMicrophone()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        let words = await collecting?.value ?? ""
        forget()
        return words
    }

    func cancel() async {
        stopMicrophone()
        await analyzer?.cancelAndFinishNow()
        collecting?.cancel()
        forget()
    }

    private func stopMicrophone() {
        for observer in watching { NotificationCenter.default.removeObserver(observer) }
        watching = []
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        input?.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        // Back to the app's resting category, so the reminder tray's sounds follow the silent switch and mix with music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    private func forget() {
        engine = nil
        analyzer = nil
        input = nil
        collecting = nil
    }

    /// Runs on the audio thread, away from the main actor: each buffer goes to the analyzer in its format, and its
    /// loudness to the waveform.
    private nonisolated static func tap(
        _ converter: Converter, input: AsyncStream<AnalyzerInput>.Continuation,
        level: @escaping @MainActor (CGFloat) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let loudness = Self.loudness(buffer)
            Task { @MainActor in level(loudness) }
            if let converted = converter.convert(buffer) { input.yield(AnalyzerInput(buffer: converted)) }
        }
    }

    /// How loud a buffer is, 0 to 1: its root mean square, scaled so talking fills most of the bar.
    private nonisolated static func loudness(_ buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        return CGFloat(min(1, (sum / Float(buffer.frameLength)).squareRoot() * 8))
    }
}

/// The microphone's buffers in the analyzer's format. Used only on the audio thread, one buffer at a time.
private final class Converter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat

    init(_ converter: AVAudioConverter, to format: AVAudioFormat) {
        self.converter = converter
        self.format = format
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        let given = Given()
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if given.done {
                status.pointee = .noDataNow
                return nil
            }
            given.done = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? converted : nil
    }

    /// Whether the one buffer was handed over yet.
    private final class Given: @unchecked Sendable { var done = false }
}

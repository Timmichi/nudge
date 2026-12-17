import AVFoundation
import Speech

/// Apple's speech-to-text on the phone (spec 010, "Speaking": SpeechAnalyzer, free, the audio never leaves the phone).
/// It's a system framework, not an AI service, so "never call an AI model from the phone" still holds. The first time
/// in a language, iOS may download its speech model.
@MainActor final class SpeechListener: Listening {
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var collecting: Task<String, Never>?

    func start(level: @escaping @MainActor (CGFloat) -> Void) async throws {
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

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let engine = AVAudioEngine()
        let heard = engine.inputNode.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: heard, to: format) else { throw ListeningProblem.language }
        engine.inputNode.installTap(
            onBus: 0, bufferSize: 4096, format: heard,
            block: Self.tap(Converter(converter, to: format), input: input, level: level))

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        collecting = Task {
            var words: [String] = []
            do {
                for try await result in transcriber.results { words.append(String(result.text.characters)) }
            } catch {}
            return words.joined(separator: " ")
        }
        try await analyzer.start(inputSequence: stream)
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.analyzer = analyzer
        self.input = input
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
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        input?.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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

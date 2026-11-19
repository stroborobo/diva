// Parakeet v3 (FluidAudio's AsrManager, models loaded once). FluidAudio's
// SlidingWindowAsrManager shows no text before its first window is full
// (about 7 s of audio even with small chunks, see probe/sliding-window), so
// Diva windows itself: the audio since the last confirmed word is decoded
// again every time the decoder keeps up (first text after about 1 s), and
// words are confirmed by DivaCore.Segmenter, so the cost stays bounded.
import AVFoundation
import DivaCore
import FluidAudio

actor Recognizer {
    private var models: AsrModels?
    private var asr: AsrManager?
    private var engine: AVAudioEngine?
    private var loop: Task<Void, Never>?
    private let buffer = SampleBuffer()
    private var windowing = Windowing()
    /// Every result of this dictation, for the recording.
    private var results: [Recording.Result] = []
    private var language: Language?

    nonisolated static func modelOnDisk() -> Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3))
    }

    nonisolated static var languages: [Language] { Language.allCases }

    /// Downloads the model first when it isn't on the Mac; the warm-up
    /// compiles the CoreML graph so the first dictation is not slow.
    func load() async throws {
        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.models = models
        asr = manager
        _ = try await decode([Float](repeating: 0, count: 16000))
    }

    func unload() async {
        await cancel()
        asr = nil
        models = nil
    }

    private func decode(_ samples: [Float]) async throws -> [Word] {
        guard let asr else { throw ASRError.notInitialized }
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        let result = try await asr.transcribe(samples, decoderState: &state, language: language)
        return buildWordTimings(from: result.tokenTimings ?? []).map {
            Word(text: $0.word, start: $0.startTime, end: $0.endTime)
        }
    }

    /// `onText(confirmed, marked, audioHeard)` is called on every new recognition; the
    /// marked text starts with the space that joins it to the confirmed text.
    func start(language: String?, onText: @escaping @Sendable (String, String, Double) -> Void) async throws {
        guard asr != nil else { throw ASRError.notInitialized }
        await cancel()
        self.language = language.flatMap(Language.init(rawValue:))
        windowing = Windowing()
        results = []
        buffer.reset()

        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw ASRError.invalidAudioData }
        let converter = AudioConverter()
        let buffer = self.buffer
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { pcm, _ in
            if let samples = try? converter.resampleBuffer(pcm) { buffer.append(samples) }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine

        loop = Task { [weak self] in
            var decoded = 0
            while !Task.isCancelled {
                let count = buffer.count
                // below a third of a second there is nothing worth showing
                guard count > decoded, count >= 5_333, let self else {
                    try? await Task.sleep(for: .milliseconds(40))
                    continue
                }
                decoded = count
                if let text = await self.step(), !Task.isCancelled { onText(text.confirmed, text.marked, Double(buffer.total) / 16_000) }
                decoded = min(decoded, buffer.count) // the segment may have been trimmed
            }
        }
    }

    /// One decode of the current segment; confirms words and trims the audio.
    private func step() async -> (confirmed: String, marked: String)? {
        let samples = buffer.snapshot()
        guard let words = try? await decode(samples) else { return nil }
        let drop = windowing.update(words: words, segmentDuration: Double(samples.count) / 16_000)
        buffer.drop(first: Int(drop * 16_000))
        let text = windowing.text
        if results.last.map({ $0.confirmed != text.confirmed || $0.marked != text.marked }) ?? true {
            results.append(.init(audioSeconds: Double(buffer.total) / 16_000, confirmed: text.confirmed, marked: text.marked))
        }
        return text
    }

    /// What one dictation took, for the log (no text).
    struct Summary: Sendable {
        var windows: Int
        var audioSeconds: Double
        var finalDecoded: Bool
        /// The whole dictation's audio (16 kHz) and every result, for the recording.
        var audio: [Float]
        var results: [Recording.Result]
    }

    private func summary(finalDecoded: Bool) -> Summary {
        Summary(windows: windowing.windows, audioSeconds: Double(buffer.total) / 16_000,
                finalDecoded: finalDecoded, audio: buffer.everything(), results: results)
    }

    /// Stops the microphone and returns everything recognized in this dictation.
    func finish() async -> (text: String, summary: Summary) {
        // The tap hands over audio in blocks of about 0.1 s: wait for the last
        // one, so the words said right before the stop are in the buffer.
        try? await Task.sleep(for: .milliseconds(200))
        stopMicrophone()
        loop?.cancel()
        await loop?.value
        loop = nil
        let samples = buffer.snapshot()
        var decodes: [[Word]] = []
        if samples.count >= 1_600 {
            for silence in Self.trailingSilence {
                if let words = try? await decode(samples + silence) { decodes.append(words) }
            }
            windowing.finish(decodes: decodes)
        }
        let decoded = !decodes.isEmpty
        let (c, m) = windowing.text
        results.append(.init(audioSeconds: Double(buffer.total) / 16_000, confirmed: c, marked: m + " (final)"))
        return (c + m, summary(finalDecoded: decoded))
    }

    /// The recognizer may drop a last word that ends right at the end of the
    /// audio; silence after it lets it close the word. Two lengths give two
    /// slightly different inputs, in case one decode skips a phrase.
    static let trailingSilence = [16_000, 24_000].map { [Float](repeating: 0, count: $0) }

    /// Stops without a final recognition; returns what was heard, for the recording.
    @discardableResult
    func cancel() async -> Summary {
        stopMicrophone()
        loop?.cancel()
        await loop?.value
        loop = nil
        return summary(finalDecoded: false)
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

/// Samples of the current segment, appended by the audio thread.
final class SampleBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var heard = 0
    private var all: [Float] = []

    var count: Int { lock.withLock { samples.count } }
    /// All samples since `reset`, including those already dropped.
    var total: Int { lock.withLock { heard } }
    func append(_ new: [Float]) { lock.withLock { samples.append(contentsOf: new); all.append(contentsOf: new); heard += new.count } }
    /// All samples since `reset`, for the recording.
    func everything() -> [Float] { lock.withLock { all } }
    func snapshot() -> [Float] { lock.withLock { samples } }
    func reset() { lock.withLock { samples.removeAll(); all.removeAll(); heard = 0 } }
    func drop(first n: Int) { lock.withLock { samples.removeFirst(min(n, samples.count)) } }
}

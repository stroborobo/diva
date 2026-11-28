// Parakeet v3 (FluidAudio's AsrManager, models loaded once). FluidAudio's
// SlidingWindowAsrManager shows no text before its first window is full
// (about 7 s of audio even with small chunks, see probe/sliding-window), so
// Diva windows itself: the audio since the last confirmed word is decoded
// again every time the decoder keeps up (first text after about 1 s), and
// words are confirmed by DivaCore.Segmenter, so the cost stays bounded.
// FluidAudio's VAD rates the audio first: DivaCore.Hearing passes only
// speech on, and decodes only when new speech arrived.
import AVFoundation
import DivaCore
import FluidAudio

actor Recognizer {
    private var models: AsrModels?
    private var asr: AsrManager?
    private var vad: VadManager?
    private var engine: AVAudioEngine?
    private var loop: Task<Void, Never>?
    private let buffer = SampleBuffer()
    private var hearing = Hearing()
    /// Every result of this dictation, for the recording.
    private var results: [Recording.Result] = []
    private var language: Language?

    nonisolated static func modelOnDisk() -> Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3))
    }

    /// Downloads the model first when it isn't on the Mac; the warm-up
    /// compiles the CoreML graph so the first dictation is not slow.
    func load() async throws {
        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.models = models
        asr = manager
        vad = try await VadManager()
        _ = try await decode([Float](repeating: 0, count: Audio.sampleRate))
    }

    func unload() async {
        await cancel()
        asr = nil
        vad = nil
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

    /// Frames per microphone tap callback.
    private static let tapBufferFrames: AVAudioFrameCount = 4096
    /// Pause of the decode loop when no decode is due.
    private static let idlePause: Duration = .milliseconds(40)
    /// Waited at the stop: the tap hands over audio in blocks of about 0.1 s,
    /// so the words said right before the stop are in the buffer after it.
    private static let drainPause: Duration = .milliseconds(200)

    /// `onText(confirmed, marked, speechHeard)` is called on every new recognition; the
    /// marked text starts with the space that joins it to the confirmed text.
    func start(language: String?, onText: @escaping @Sendable (String, String, Double) -> Void) async throws {
        guard asr != nil else { throw ASRError.notInitialized }
        await cancel()
        self.language = language.flatMap(Language.init(rawValue:))
        hearing = Hearing()
        results = []
        buffer.reset()
        heardUpTo = 0
        vadState = VadStreamState.initial()

        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw ASRError.invalidAudioData }
        let converter = AudioConverter()
        let buffer = self.buffer
        node.installTap(onBus: 0, bufferSize: Self.tapBufferFrames, format: format) { pcm, _ in
            if let samples = try? converter.resampleBuffer(pcm) { buffer.append(samples) }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine

        loop = Task { [weak self] in
            while !Task.isCancelled, let self {
                await self.hear()
                guard await self.hearing.due else {
                    try? await Task.sleep(for: Self.idlePause)
                    continue
                }
                if let text = await self.step(), !Task.isCancelled {
                    onText(text.confirmed, text.marked, await self.hearing.speech.seconds)
                }
            }
        }
    }

    private var heardUpTo = 0
    private var vadState = VadStreamState.initial()

    /// Passes the new audio on and has the VAD rate every complete chunk.
    private func hear() async {
        let new = buffer.samples(from: heardUpTo)
        heardUpTo += new.count
        hearing.append(new)
        while let chunk = hearing.nextChunk {
            // Without a rating the chunk counts as speech: better decoded once too often than lost.
            var probability: Float = 1
            if let vad, let r = try? await vad.processStreamingChunk(chunk, state: vadState) {
                vadState = r.state
                probability = r.probability
            }
            hearing.rated(probability: probability)
        }
    }

    /// One decode of the current segment; confirms words and trims the audio.
    private func step() async -> (confirmed: String, marked: String)? {
        let samples = hearing.segment
        guard let words = try? await decode(samples) else { return nil }
        let text = hearing.decoded(words, count: samples.count)
        if results.last.map({ $0.confirmed != text.confirmed || $0.marked != text.marked }) ?? true {
            results.append(.init(audioSeconds: Double(buffer.total) / Double(Audio.sampleRate), confirmed: text.confirmed, marked: text.marked))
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
        Summary(windows: hearing.windowing.windows, audioSeconds: Double(buffer.total) / Double(Audio.sampleRate),
                finalDecoded: finalDecoded, audio: buffer.everything(), results: results)
    }

    /// Stops the microphone and returns everything recognized in this dictation.
    func finish() async -> (text: String, summary: Summary) {
        try? await Task.sleep(for: Self.drainPause)
        stopMicrophone()
        loop?.cancel()
        await loop?.value
        loop = nil
        await hear()
        hearing.flush()
        let samples = hearing.segment
        var decodes: [[Word]] = []
        if samples.count >= Hearing.minimumFinalSamples {
            for silence in Self.trailingSilence {
                if let words = try? await decode(samples + silence) { decodes.append(words) }
            }
            _ = hearing.finish(decodes: decodes)
        }
        let decoded = !decodes.isEmpty
        let (c, m) = hearing.windowing.text
        results.append(.init(audioSeconds: Double(buffer.total) / Double(Audio.sampleRate), confirmed: c, marked: m + " (final)"))
        return (c + m, summary(finalDecoded: decoded))
    }

    static let trailingSilence = Hearing.trailingSilenceSeconds.map {
        [Float](repeating: 0, count: Int($0 * Double(Audio.sampleRate)))
    }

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

/// The dictation's samples, appended by the audio thread.
final class SampleBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Float] = []

    /// All samples since `reset`.
    var total: Int { lock.withLock { all.count } }
    func append(_ new: [Float]) { lock.withLock { all.append(contentsOf: new) } }
    /// All samples since `reset`, for the recording.
    func everything() -> [Float] { lock.withLock { all } }
    /// The samples from index `start` on.
    func samples(from start: Int) -> [Float] { lock.withLock { start < all.count ? Array(all[start...]) : [] } }
    func reset() { lock.withLock { all.removeAll() } }
}

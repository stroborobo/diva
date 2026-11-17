import AVFoundation
import FluidAudio
import Foundation
import Speech
import WhisperKit

/// What an engine shows right now: `stable` won't change any more,
/// `volatile` may still be rewritten.
struct Update: Sendable {
    let engine: String
    let stable: String
    let volatile: String
    let final: Bool
}

typealias Publish = @Sendable (Update) -> Void

/// One recognizer. All audio is 16 kHz mono Float. Calls arrive in order:
/// begin, feed..., end; then begin again for the next utterance.
protocol Engine: Actor {
    nonisolated var name: String { get }
    func prepare() async throws
    func begin() async throws
    func feed(_ samples: [Float]) async throws
    func end() async throws -> String
}

// MARK: - Re-decode: run a whole-utterance model again and again

/// Runs `decode` over everything said so far as often as it keeps up, so the
/// text can change anywhere while speaking: the mid-speech correction Bo
/// asked for, with the same model. Chat lines are short; past the model's
/// window (Parakeet 15 s, Whisper 30 s) the decoders chunk on their own.
actor Redecoder: Engine {
    nonisolated let name: String
    private let load: @Sendable () async throws -> Void
    private let decode: @Sendable ([Float]) async throws -> String
    private let publish: Publish
    private let minGap: Duration
    private var samples: [Float] = []
    private var decodedCount = 0
    private var loop: Task<Void, Never>?

    init(name: String, minGap: Duration, publish: @escaping Publish,
         load: @escaping @Sendable () async throws -> Void,
         decode: @escaping @Sendable ([Float]) async throws -> String) {
        self.name = name
        self.minGap = minGap
        self.publish = publish
        self.load = load
        self.decode = decode
    }

    func prepare() async throws {
        try await load()
        _ = try await decode([Float](repeating: 0, count: 16000)) // warm-up compiles the CoreML graph
    }

    func begin() {
        samples = []
        decodedCount = 0
        loop = Task { await self.run() }
    }

    func feed(_ chunk: [Float]) { samples.append(contentsOf: chunk) }

    private func run() async {
        let clock = ContinuousClock()
        while !Task.isCancelled {
            // below half a second there is nothing worth showing yet
            guard samples.count > decodedCount, samples.count >= 8000 else {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            let started = clock.now
            let snapshot = samples
            decodedCount = snapshot.count
            if let text = try? await decode(snapshot), !Task.isCancelled {
                publish(Update(engine: name, stable: "", volatile: text, final: false))
            }
            let rest = minGap - (clock.now - started)
            if rest > .zero { try? await Task.sleep(for: rest) }
        }
    }

    func end() async throws -> String {
        loop?.cancel()
        await loop?.value
        let text = samples.count >= 1600 ? try await decode(samples) : ""
        publish(Update(engine: name, stable: text, volatile: "", final: true))
        return text
    }
}

enum Engines {
    static func parakeet(publish: @escaping Publish) -> Redecoder {
        let manager = AsrManager()
        return Redecoder(
            name: "Parakeet v3", minGap: .milliseconds(250), publish: publish,
            load: { try await manager.loadModels(AsrModels.downloadAndLoad(version: .v3)) },
            decode: { samples in
                var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
                return try await manager.transcribe(samples, decoderState: &state).text
            })
    }

    static func whisper(language: String, publish: @escaping Publish) -> Redecoder {
        let box = WhisperBox(language: language)
        return Redecoder(
            name: "Whisper large-v3-turbo", minGap: .milliseconds(400), publish: publish,
            load: { try await box.load() },
            decode: { samples in try await box.decode(samples) })
    }
}

/// Holds the WhisperKit pipe, which only exists after the download.
actor WhisperBox {
    private var pipe: WhisperKit?
    private let options: DecodingOptions

    init(language: String) {
        options = DecodingOptions(language: language, detectLanguage: false,
                                  skipSpecialTokens: true, withoutTimestamps: true)
    }

    func load() async throws {
        pipe = try await WhisperKit(WhisperKitConfig(model: "openai_whisper-large-v3-v20240930_turbo_632MB"))
    }

    func decode(_ samples: [Float]) async throws -> String {
        guard let pipe else { return "" }
        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        return results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Nemotron: a real streaming model

/// Cache-aware streaming: hears 560 ms chunks and extends its text; earlier
/// words rarely change.
actor Nemotron: Engine {
    nonisolated let name = "Nemotron 3.5 streaming"
    private let manager = StreamingNemotronMultilingualAsrManager()
    private let locale: String
    private let publish: Publish

    init(locale: String, publish: @escaping Publish) {
        self.locale = locale
        self.publish = publish
    }

    func prepare() async throws {
        let dir = try await StreamingNemotronMultilingualAsrManager.downloadVariant(languageCode: locale, chunkMs: 560)
        try await manager.loadModels(from: dir)
        await manager.setLanguage(locale)
    }

    func begin() async { await manager.reset() }

    func feed(_ samples: [Float]) async throws {
        _ = try await manager.process(samples: samples)
        let text = await manager.getPartialTranscript()
        publish(Update(engine: name, stable: text, volatile: "", final: false))
    }

    func end() async throws -> String {
        let text = try await manager.finish()
        publish(Update(engine: name, stable: text, volatile: "", final: true))
        return text
    }
}

// MARK: - Apple SpeechAnalyzer

/// Apple's on-device recognizer (macOS 26), not the classic dictation. One
/// locale per transcriber.
actor Apple: Engine {
    nonisolated let name = "Apple SpeechAnalyzer"
    private let locale: Locale
    private let publish: Publish
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Error>?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    private var finalized = ""
    private var volatile = ""

    init(locale: Locale, publish: @escaping Publish) {
        self.locale = locale
        self.publish = publish
    }

    private func transcriber() -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [],
                          reportingOptions: [.volatileResults], attributeOptions: [])
    }

    func prepare() async throws {
        guard await SpeechTranscriber.supportedLocales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) })
        else { throw BenchError("SpeechTranscriber does not support \(locale.identifier)") }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber()]) {
            try await request.downloadAndInstall()
        }
    }

    func begin() async throws {
        finalized = ""
        volatile = ""
        let module = transcriber()
        let analyzer = SpeechAnalyzer(modules: [module])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        else { throw BenchError("no audio format for SpeechAnalyzer") }
        self.format = format
        converter = AVAudioConverter(from: Audio.format16k, to: format)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation
        results = Task {
            for try await result in module.results {
                self.got(String(result.text.characters), final: result.isFinal)
            }
        }
        try await analyzer.start(inputSequence: stream)
        self.analyzer = analyzer
    }

    private func got(_ text: String, final: Bool) {
        if final { finalized += text; volatile = "" } else { volatile = text }
        publish(Update(engine: name, stable: finalized, volatile: volatile, final: false))
    }

    func feed(_ samples: [Float]) throws {
        guard let converter, let format else { return }
        input?.yield(AnalyzerInput(buffer: try Audio.convert(samples, with: converter, to: format)))
    }

    func end() async throws -> String {
        input?.finish()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        _ = try? await results?.value
        let text = finalized + volatile
        publish(Update(engine: name, stable: text, volatile: "", final: true))
        return text
    }
}

struct BenchError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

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
/// text can change anywhere while speaking: the mid-speech correction the author
/// wanted, with the same model. Chat lines are short; past the model's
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
    static func parakeet(wordsFile: String?, publish: @escaping Publish) -> Redecoder {
        let box = ParakeetBox(wordsFile: wordsFile)
        return Redecoder(
            name: "Parakeet v3", minGap: .milliseconds(250), publish: publish,
            load: { try await box.load() },
            decode: { samples in try await box.decode(samples) })
    }

    static func whisper(language: String, prompt: String, publish: @escaping Publish) -> Redecoder {
        let box = WhisperBox(language: language, prompt: prompt)
        return Redecoder(
            name: "Whisper large-v3-turbo", minGap: .milliseconds(400), publish: publish,
            load: { try await box.load() },
            decode: { samples in try await box.decode(samples) })
    }
}

/// Parakeet plus, with a word list, FluidAudio's vocabulary boosting: a
/// small CTC model spots the listed terms in the audio and swaps them into
/// the text where they fit.
actor ParakeetBox {
    private let manager = AsrManager()
    private let wordsFile: String?
    private var boost: VocabularyBoostingSession?

    init(wordsFile: String?) { self.wordsFile = wordsFile }

    func load() async throws {
        try await manager.loadModels(AsrModels.downloadAndLoad(version: .v3))
        if let wordsFile {
            let (vocabulary, ctc) = try await CustomVocabularyContext.loadWithCtcTokens(from: wordsFile)
            boost = try await VocabularyBoostingSession(vocabulary: vocabulary, ctcModels: ctc)
        }
    }

    func decode(_ samples: [Float]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(samples, decoderState: &state)
        if let boost,
           let out = await boost.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: samples),
           out.wasModified {
            return out.text
        }
        return result.text
    }
}

/// Holds the WhisperKit pipe, which only exists after the download. The
/// prompt (a sentence of context or the word list) is read as text that came
/// before, the usual way to bias Whisper's spelling.
actor WhisperBox {
    private var pipe: WhisperKit?
    private var options: DecodingOptions
    private let prompt: String

    init(language: String, prompt: String) {
        self.prompt = prompt
        options = DecodingOptions(language: language, detectLanguage: false,
                                  skipSpecialTokens: true, withoutTimestamps: true)
    }

    func load() async throws {
        pipe = try await WhisperKit(WhisperKitConfig(model: "openai_whisper-large-v3-v20240930_turbo_632MB"))
    }

    /// The tokenizer only exists after the first transcription, not after
    /// loading, so the prompt is encoded as soon as it shows up.
    private func applyPrompt() {
        guard !prompt.isEmpty, options.promptTokens == nil, let tokenizer = pipe?.tokenizer else { return }
        let begin = tokenizer.specialTokens.specialTokenBegin
        options.promptTokens = tokenizer.encode(text: " " + prompt).filter { $0 < begin }
    }

    func decode(_ samples: [Float]) async throws -> String {
        guard let pipe else { return "" }
        applyPrompt()
        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        applyPrompt() // the warm-up run in prepare() makes it available for every real one
        if !prompt.isEmpty, options.promptTokens?.isEmpty ?? true {
            throw BenchError("Whisper prompt could not be encoded; no tokenizer")
        }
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
    private let wordsFile: String?
    private let boost: Float?
    private let publish: Publish

    init(locale: String, wordsFile: String?, boost: Float?, publish: @escaping Publish) {
        self.locale = locale
        self.wordsFile = wordsFile
        self.boost = boost
        self.publish = publish
    }

    func prepare() async throws {
        let dir = try await StreamingNemotronMultilingualAsrManager.downloadVariant(languageCode: locale, chunkMs: 560)
        try await manager.loadModels(from: dir)
        await manager.setLanguage(locale)
        if let wordsFile { // hotword biasing while decoding
            let vocabulary = try CustomVocabularyContext.loadVocabularyFile(at: URL(fileURLWithPath: wordsFile))
            // A bonus per token that continues a listed term; FluidAudio's
            // default is 4.5 (the file loader's weight 10 falls back to it).
            let terms = vocabulary.terms.map { term in
                boost.map { CustomVocabularyTerm(text: term.text, weight: $0, aliases: term.aliases) } ?? term
            }
            await manager.setCustomVocabulary(terms)
        }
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

/// Apple's on-device recognizers (macOS 26), one locale each. The
/// SpeechTranscriber model ignores contextual strings; only the
/// DictationTranscriber reads them, so a word list needs `dictation`.
actor Apple: Engine {
    nonisolated let name: String
    private let dictation: Bool
    private let locale: Locale
    private let words: [String]
    private let publish: Publish
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Error>?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    private var finalized = ""
    private var volatile = ""

    init(locale: Locale, dictation: Bool, words: [String], publish: @escaping Publish) {
        name = dictation ? "Apple DictationTranscriber" : "Apple SpeechAnalyzer"
        self.dictation = dictation
        self.locale = locale
        self.words = words
        self.publish = publish
    }

    /// The module plus a task that hands its results to `got`.
    private func transcriber() -> (any SpeechModule, () -> Task<Void, Error>) {
        if dictation {
            let module = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
            return (module, { Task { for try await r in module.results { await self.got(String(r.text.characters), final: r.isFinal) } } })
        }
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                       reportingOptions: [.volatileResults], attributeOptions: [])
        return (module, { Task { for try await r in module.results { await self.got(String(r.text.characters), final: r.isFinal) } } })
    }

    func prepare() async throws {
        let supported = dictation ? await DictationTranscriber.supportedLocales : await SpeechTranscriber.supportedLocales
        guard supported.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) })
        else { throw BenchError("\(name) does not support \(locale.identifier)") }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber().0]) {
            try await request.downloadAndInstall()
        }
    }

    func begin() async throws {
        finalized = ""
        volatile = ""
        let (module, listen) = transcriber()
        let analyzer = SpeechAnalyzer(modules: [module])
        if !words.isEmpty { // contextual strings: terms the model should prefer
            let context = AnalysisContext()
            context.contextualStrings[.general] = words
            try await analyzer.setContext(context)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        else { throw BenchError("no audio format for SpeechAnalyzer") }
        self.format = format
        converter = AVAudioConverter(from: Audio.format16k, to: format)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation
        results = listen()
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

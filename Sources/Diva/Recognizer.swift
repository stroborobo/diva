// Parakeet v3 through FluidAudio's sliding-window manager: the models stay
// loaded; each dictation gets its own manager (the language hint is part of
// its config) and its own microphone tap.
import AVFoundation
import FluidAudio

actor Recognizer {
    private var models: AsrModels?
    private var manager: SlidingWindowAsrManager?
    private var engine: AVAudioEngine?
    private var pump: Task<Void, Never>?

    nonisolated static func modelOnDisk() -> Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3))
    }

    nonisolated static var languages: [Language] { Language.allCases }

    /// Downloads the model first when it isn't on the Mac.
    func load() async throws {
        models = try await AsrModels.downloadAndLoad(version: .v3)
    }

    func unload() async {
        await cancel()
        models = nil
    }

    /// `onText(confirmed, volatile)` is called on every new recognition.
    func start(language: String?, onText: @escaping @Sendable (String, String) -> Void) async throws {
        guard let models else { throw ASRError.notInitialized }
        await cancel()
        let config = SlidingWindowAsrConfig.streaming
            .applying(language: language.flatMap(Language.init(rawValue:)))
        let manager = SlidingWindowAsrManager(config: config)
        try await manager.loadModels(models)
        try await manager.startStreaming(source: .microphone)
        self.manager = manager

        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            manager.streamAudio(buffer)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine

        pump = Task {
            for await update in await manager.transcriptionUpdates {
                // The manager joins confirmed and volatile with a space; the
                // field already holds the confirmed part, so the marked text
                // carries that space.
                let separator = update.confirmedTranscript.isEmpty || update.volatileTranscript.isEmpty ? "" : " "
                onText(update.confirmedTranscript, separator + update.volatileTranscript)
            }
        }
    }

    /// Stops the microphone and returns everything recognized in this dictation.
    func finish() async -> String {
        stopMicrophone()
        guard let manager else { return "" }
        let text = (try? await manager.finish()) ?? ""
        pump?.cancel()
        pump = nil
        self.manager = nil
        return text
    }

    func cancel() async {
        stopMicrophone()
        pump?.cancel()
        pump = nil
        await manager?.cancel()
        manager = nil
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

// Feeds a WAV through SlidingWindowAsrManager in real time and prints every
// update (elapsed time, confirmed, volatile) and the final text: shows the
// first-text latency, how confirmed/volatile are joined and what finish() returns.
import AVFoundation
import FluidAudio

/// Window layout from the command line: chunk left right (seconds); default is FluidAudio's `.streaming`.
func config() -> SlidingWindowAsrConfig {
    let a = CommandLine.arguments.dropFirst(2).compactMap(Double.init)
    guard a.count == 3 else { return SlidingWindowAsrConfig.streaming.applying(language: .english) }
    return SlidingWindowAsrConfig(chunkSeconds: a[0], hypothesisChunkSeconds: 1.0, leftContextSeconds: a[1],
                                  rightContextSeconds: a[2], minContextForConfirmation: 10.0,
                                  confirmationThreshold: 0.8, language: .english)
}

func main() async throws {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let models = try await AsrModels.downloadAndLoad(version: .v3)
    let manager = SlidingWindowAsrManager(config: config())
    let t0 = Date()
    try await manager.loadModels(models)
    print(String(format: "manager load %.2fs", Date().timeIntervalSince(t0)))
    try await manager.startStreaming(source: .microphone)
    let start = Date()
    let reader = Task {
        for await u in await manager.transcriptionUpdates {
            print(String(format: "%6.2fs conf=%@ | vol=%@", Date().timeIntervalSince(start),
                         u.confirmedTranscript.debugDescription, u.volatileTranscript.debugDescription))
        }
    }
    let file = try AVAudioFile(forReading: url)
    let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
    while file.framePosition < file.length {
        let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)!
        try file.read(into: buf, frameCount: chunk)
        await manager.streamAudio(buf)
        try await Task.sleep(for: .milliseconds(100))
    }
    let fin = Date()
    let text = try await manager.finish()
    print(String(format: "finish took %.2fs: %@", Date().timeIntervalSince(fin), text.debugDescription))
    reader.cancel()
}
try await main()

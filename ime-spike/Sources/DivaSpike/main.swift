// Spike: can an input method listen to the microphone itself and put
// Parakeet's live text into the focused field as marked text?
// Press "d" in a text field while Diva Spike is the input source to start,
// "d" again to stop and commit. Log: ~/Library/Logs/DivaSpike.log
import AVFoundation
import Cocoa
import FluidAudio
import InputMethodKit

// TODO(refactor): Microphone, to16k and the decode loop are copied from
// asr-bench; once the spike holds, Diva gets one shared module for them.

func log(_ message: String) {
    let line = "\(Date().formatted(.iso8601)) \(message)\n"
    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/DivaSpike.log")
    if let handle = try? FileHandle(forWritingTo: url) {
        handle.seekToEndOfFile()
        handle.write(line.data(using: .utf8)!)
        try? handle.close()
    } else {
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}

let format16k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000,
                              channels: 1, interleaved: false)!

func to16k(_ input: AVAudioPCMBuffer, with converter: AVAudioConverter) -> [Float] {
    let capacity = AVAudioFrameCount(Double(input.frameLength) * 16000 / input.format.sampleRate) + 32
    let output = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: capacity)!
    var given = false
    var error: NSError?
    converter.convert(to: output, error: &error) { _, status in
        if given { status.pointee = .noDataNow; return nil }
        given = true
        status.pointee = .haveData
        return input
    }
    guard error == nil else { return [] }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

/// Parakeet v3 on the Neural Engine; decodes a whole utterance at once.
actor Parakeet {
    private let manager = AsrManager()
    private(set) var ready = false

    func load() async throws {
        try await manager.loadModels(AsrModels.downloadAndLoad(version: .v3))
        _ = try await decode([Float](repeating: 0, count: 16000)) // warm-up compiles the CoreML graph
        ready = true
    }

    func decode(_ samples: [Float]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(samples, decoderState: &state).text
    }
}

/// One utterance: microphone in, Parakeet over everything said so far as
/// often as it keeps up, each new text out through `onText` on the main
/// thread. The re-decode is what lets the text change anywhere mid-speech.
final class Utterance: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var loop: Task<Void, Never>?
    private let parakeet: Parakeet

    init(parakeet: Parakeet) { self.parakeet = parakeet }

    func start(onText: @escaping @MainActor (String) -> Void) throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let converter = AVAudioConverter(from: format, to: format16k) else {
            throw NSError(domain: "DivaSpike", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "no usable microphone format: \(format)"])
        }
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            let chunk = to16k(buffer, with: converter)
            guard let self, !chunk.isEmpty else { return }
            self.lock.withLock { self.samples.append(contentsOf: chunk) }
        }
        engine.prepare()
        try engine.start()
        log("microphone started: \(format)")
        loop = Task { [parakeet] in
            var decoded = 0
            while !Task.isCancelled {
                let snapshot = self.lock.withLock { self.samples }
                // below half a second there is nothing worth showing yet
                guard snapshot.count > decoded, snapshot.count >= 8000 else {
                    try? await Task.sleep(for: .milliseconds(50))
                    continue
                }
                decoded = snapshot.count
                if let text = try? await parakeet.decode(snapshot), !Task.isCancelled {
                    await onText(text)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func stop() async -> String {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        loop?.cancel()
        await loop?.value
        let all = lock.withLock { samples }
        log("microphone stopped: \(all.count) samples (\(Double(all.count) / 16000) s)")
        guard all.count >= 1600 else { return "" }
        return (try? await parakeet.decode(all)) ?? ""
    }
}

let parakeet = Parakeet()
let notFound = NSRange(location: NSNotFound, length: NSNotFound)

@objc(DivaSpikeController)
final class DivaSpikeController: IMKInputController {
    private enum State { case idle, notice, listening(Utterance), finishing }
    private var state = State.idle

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard event.type == .keyDown, event.characters == "d" else {
            if case .idle = state { return false }
            return true // keep keys out of the field while Diva owns the marked text
        }
        switch state {
        case .idle: begin()
        case .notice: show(""); state = .idle
        case .listening(let utterance): finish(utterance)
        case .finishing: break
        }
        return true
    }

    private func begin() {
        Task { @MainActor in
            guard await parakeet.ready else { return notice("Diva: Parakeet lädt noch") }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                log("microphone access denied")
                return notice("Diva: kein Mikrofonzugriff")
            }
            let utterance = Utterance(parakeet: parakeet)
            do {
                try utterance.start { [weak self] text in self?.show(text) }
                state = .listening(utterance)
                show("…")
            } catch {
                log("microphone failed: \(error.localizedDescription)")
                notice("Diva: Mikrofon geht nicht")
            }
        }
    }

    private func finish(_ utterance: Utterance) {
        state = .finishing
        Task { @MainActor in
            let text = await utterance.stop()
            log("final: \(text)")
            if text.isEmpty { show("") } else { client()?.insertText(text, replacementRange: notFound) }
            state = .idle
        }
    }

    private func notice(_ text: String) {
        state = .notice
        show(text)
    }

    /// Uses `client()`, the field focused now, not the one at the key press.
    private func show(_ text: String) {
        client()?.setMarkedText(text, selectionRange: NSRange(location: text.utf16.count, length: 0),
                                replacementRange: notFound)
    }

    /// Focus left the field: drop the marked text; the spike doesn't follow.
    override func commitComposition(_ sender: Any!) {
        if case .listening(let utterance) = state { finish(utterance) }
    }
}

log("starting, microphone authorization: \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)")
Task {
    do {
        try await parakeet.load()
        log("Parakeet ready")
    } catch {
        log("Parakeet failed: \(error)")
    }
}
let info = Bundle.main.infoDictionary!
let server = IMKServer(name: info["InputMethodConnectionName"] as? String,
                       bundleIdentifier: Bundle.main.bundleIdentifier)
_ = server
NSApplication.shared.run()

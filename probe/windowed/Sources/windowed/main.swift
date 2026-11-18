// The windowing of Sources/Diva/Recognizer.swift fed from a WAV in real time:
// prints elapsed time, decode time, confirmed and marked text per step.
import AVFoundation
import DivaCore
import FluidAudio

func main() async throws {
    let models = try await AsrModels.downloadAndLoad(version: .v3)
    let asr = AsrManager()
    try await asr.loadModels(models)
    func decode(_ s: [Float]) async throws -> [Word] {
        var st = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        let r = try await asr.transcribe(s, decoderState: &st, language: .english)
        return buildWordTimings(from: r.tokenTimings ?? []).map { Word(text: $0.word, start: $0.startTime, end: $0.endTime) }
    }
    _ = try await decode([Float](repeating: 0, count: 16000))
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
    let conv = AudioConverter()
    var segment: [Float] = []
    var confirmed: [Word] = []
    let start = Date()
    let chunk = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
    var fed = 0.0
    while true {
        // audio arrives in real time: feed what has "been spoken" by now
        let due = Date().timeIntervalSince(start)
        while fed < due, file.framePosition < file.length {
            let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)!
            try file.read(into: buf, frameCount: chunk)
            segment += try conv.resampleBuffer(buf)
            fed += 0.1
        }
        guard segment.count >= 5333 else { try await Task.sleep(for: .milliseconds(40)); continue }
        let t = Date()
        let words = try await decode(segment)
        let took = Date().timeIntervalSince(t)
        var rest = words
        if let c = Segmenter.confirmation(words: words, segmentDuration: Double(segment.count) / 16000) {
            confirmed += c.words; rest = Array(words.dropFirst(c.words.count)); segment.removeFirst(Int(c.cutTime * 16000))
        }
        print(String(format: "%5.2fs (decode %.2fs, seg %.1fs) conf=%@ | vol=%@", Date().timeIntervalSince(start), took,
                     Double(segment.count) / 16000, Segmenter.join(confirmed).debugDescription, Segmenter.join(rest).debugDescription))
        if file.framePosition >= file.length, Date().timeIntervalSince(start) > fed + 0.5 { break }
    }
}
try await main()

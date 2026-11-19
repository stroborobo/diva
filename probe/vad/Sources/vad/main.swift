// FluidAudio's streaming VAD on a recording, chunk by chunk (4096 samples,
// 256 ms): how much counts as speech per threshold and with the built-in
// hysteresis, and the probability per chunk with --chunks.
//   vad <audio> [--chunks]
import AVFoundation
import FluidAudio

func main() async throws {
    let args = CommandLine.arguments
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    let audio = try AudioConverter().resampleBuffer(buf)
    let vad = try await VadManager()
    var state = await vad.makeStreamState()
    var probs: [Float] = [], triggered: [Bool] = []
    var i = 0
    let t0 = Date()
    while i + 4096 <= audio.count {
        let r = try await vad.processStreamingChunk(Array(audio[i..<i + 4096]), state: state)
        state = r.state
        probs.append(r.probability); triggered.append(r.state.triggered)
        i += 4096
    }
    let secs = { (n: Int) in String(format: "%.1f s", Double(n) * 4096 / 16000) }
    print("\(args[1].split(separator: "/").last!): \(secs(probs.count)) audio, \(String(format: "%.2f", Date().timeIntervalSince(t0))) s to classify")
    for th in [0.3, 0.5, 0.7, 0.85] as [Float] { print("  p >= \(th): \(secs(probs.filter { $0 >= th }.count))") }
    print("  triggered: \(secs(triggered.filter { $0 }.count))")
    if args.contains("--chunks") {
        for (k, p) in probs.enumerated() { print(String(format: "%6.2f %.2f %@", Double(k) * 0.256, p, triggered[k] ? "S" : ".")) }
    }
}

try await main()

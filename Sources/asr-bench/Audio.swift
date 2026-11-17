import AVFoundation
import Foundation

enum Audio {
    static let format16k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000,
                                         channels: 1, interleaved: false)!

    static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            buffer.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        return buffer
    }

    /// Any input buffer to 16 kHz mono Float with a converter made for its format.
    static func to16k(_ input: AVAudioPCMBuffer, with converter: AVAudioConverter) throws -> [Float] {
        let ratio = 16000 / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 32
        let output = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: capacity)!
        var given = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return input
        }
        if let error { throw error }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// 16 kHz Float samples into whatever format an engine wants.
    static func convert(_ samples: [Float], with converter: AVAudioConverter,
                        to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let input = buffer(samples)
        let capacity = AVAudioFrameCount(Double(samples.count) * format.sampleRate / 16000) + 32
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
        var given = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return input
        }
        if let error { throw error }
        return output
    }

    static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                     frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: input)
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format16k)
        else { throw BenchError("can't convert \(url.path)") }
        return try to16k(input, with: converter)
    }

    static func write(_ samples: [Float], to url: URL) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                                       AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer(samples))
    }
}

/// The default microphone through AVAudioEngine (not ffmpeg, which dropped
/// about 11 % of the samples on this Mac), delivered as 16 kHz chunks.
final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()

    func start(_ onChunk: @escaping @Sendable ([Float]) -> Void) throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: format, to: Audio.format16k)
        else { throw BenchError("can't convert microphone format \(format)") }
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            if let samples = try? Audio.to16k(buffer, with: converter), !samples.isEmpty {
                onChunk(samples)
            }
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

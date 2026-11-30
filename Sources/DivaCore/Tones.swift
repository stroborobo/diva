// Diva's own soft tones (spec 0.4.1): synthesized from the numbers in the
// spec's Tone table, never a recorded or third-party sound. Pure: samples and
// a WAV file in memory; playing them is the edge's job.
import Foundation

public enum ToneSynth {
    struct Partial { var multiple: Double; var levelDB: Double; var extraDecayDBPerMs: Double }

    struct Recipe {
        var base: Double
        var partials: [Partial]
        var attackMs: Double
        var holdMs: Double
        var holdDBPerMs: Double
        var decayDBPerMs: Double
        var peak: Double
    }

    /// The level at which a tone ends.
    static let endDB = -50.0

    /// nil for the tones that stay system sounds (command, warning).
    static func recipe(_ tone: Tone) -> Recipe? {
        switch tone {
        case .start:
            return Recipe(base: 523, partials: [Partial(multiple: 4, levelDB: -40, extraDecayDBPerMs: 0)],
                          attackMs: 8, holdMs: 0, holdDBPerMs: 0, decayDBPerMs: 0.16, peak: 0.30)
        case .end:
            return Recipe(base: 784, partials: [Partial(multiple: 4, levelDB: -40, extraDecayDBPerMs: 0)],
                          attackMs: 25, holdMs: 0, holdDBPerMs: 0, decayDBPerMs: 0.13, peak: 0.30)
        case .aborted:
            return Recipe(base: 416,
                          partials: [Partial(multiple: 3.96, levelDB: -15, extraDecayDBPerMs: 0.04),
                                     Partial(multiple: 10.67, levelDB: -29, extraDecayDBPerMs: 0.07)],
                          attackMs: 8, holdMs: 150, holdDBPerMs: 0.03, decayDBPerMs: 0.12, peak: 0.17)
        case .command, .warning:
            return nil
        }
    }

    /// Level in dB at `ms` after the first sample: raised-cosine fade-in, then
    /// a linear fall in dB (first at the hold rate for the hold time).
    static func levelDB(_ r: Recipe, atMs ms: Double) -> Double {
        let t = max(0, ms - r.attackMs)
        let held = min(t, r.holdMs)
        return -(held * r.holdDBPerMs + (t - held) * r.decayDBPerMs)
    }

    static func durationMs(_ r: Recipe) -> Double {
        let heldDB = r.holdMs * r.holdDBPerMs
        return r.attackMs + r.holdMs + (-endDB - heldDB) / r.decayDBPerMs
    }

    /// Mono samples in -1...1 whose peak is the tone's share of full scale.
    public static func samples(_ tone: Tone, sampleRate: Double = 44100) -> [Float]? {
        guard let r = recipe(tone) else { return nil }
        let count = Int(durationMs(r) / 1000 * sampleRate)
        var raw = [Double](repeating: 0, count: count)
        for n in 0..<count {
            let ms = Double(n) / sampleRate * 1000
            let seconds = ms / 1000
            var value = sin(2 * .pi * r.base * seconds)
            for p in r.partials {
                let gain = pow(10, (p.levelDB - p.extraDecayDBPerMs * ms) / 20)
                value += gain * sin(2 * .pi * r.base * p.multiple * seconds)
            }
            let fade = ms < r.attackMs ? 0.5 - 0.5 * cos(.pi * ms / r.attackMs) : 1
            raw[n] = value * fade * pow(10, levelDB(r, atMs: ms) / 20)
        }
        let top = raw.map(abs).max() ?? 1
        return raw.map { Float($0 / top * r.peak) }
    }

    /// A 16-bit mono WAV file, for the edge to play.
    public static func wav(_ tone: Tone, sampleRate: Int = 44100) -> Data? {
        guard let samples = samples(tone, sampleRate: Double(sampleRate)) else { return nil }
        var data = Data()
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put32(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put32(16)
        put16(1); put16(1); put32(UInt32(sampleRate)); put32(UInt32(sampleRate * 2)); put16(2); put16(16)
        data.append(contentsOf: Array("data".utf8)); put32(bytes)
        for s in samples { put16(UInt16(bitPattern: Int16((s * 32767).rounded()))) }
        return data
    }
}

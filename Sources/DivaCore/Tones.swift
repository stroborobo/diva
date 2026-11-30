// Diva's own soft tones (spec 0.4.1): synthesized from the numbers in the
// spec's Tone table, never a recorded or third-party sound. Pure: samples and
// a WAV file in memory; playing them is the edge's job.
import Foundation

public enum ToneSynth {
    struct Partial { var multiple: Double; var levelDB: Double; var extraDecayDBPerMs: Double }

    struct Note {
        var base: Double
        var startMs: Double = 0
        var partials: [Partial]
        var attackMs: Double
        var holdMs: Double = 0
        var holdDBPerMs: Double = 0
        var decayDBPerMs: Double
    }

    /// Notes add up; the sum is scaled to `peak`.
    struct Recipe { var notes: [Note]; var peak: Double }

    /// The level at which a note ends.
    static let endDB = -50.0

    private static let fourth = [Partial(multiple: 4, levelDB: -40, extraDecayDBPerMs: 0)]

    /// warning plays the aborted tone: one sound for "something went wrong".
    static func recipe(_ tone: Tone) -> Recipe {
        switch tone {
        case .start:
            return Recipe(notes: [Note(base: 523, partials: fourth, attackMs: 8, decayDBPerMs: 0.16)], peak: 0.40)
        case .end:
            return Recipe(notes: [Note(base: 784, partials: fourth, attackMs: 25, decayDBPerMs: 0.13)], peak: 0.40)
        case .aborted, .warning:
            return Recipe(notes: [Note(base: 416,
                                       partials: [Partial(multiple: 3.96, levelDB: -15, extraDecayDBPerMs: 0.04),
                                                  Partial(multiple: 10.67, levelDB: -29, extraDecayDBPerMs: 0.07)],
                                       attackMs: 8, holdMs: 150, holdDBPerMs: 0.03, decayDBPerMs: 0.12)], peak: 0.23)
        case .command:
            // C E G rising; the notes overlap.
            return Recipe(notes: [Note(base: 523, partials: fourth, attackMs: 8, decayDBPerMs: 0.4),
                                  Note(base: 659, startMs: 70, partials: fourth, attackMs: 8, decayDBPerMs: 0.4),
                                  Note(base: 784, startMs: 140, partials: fourth, attackMs: 8, decayDBPerMs: 0.18)],
                          peak: 0.40)
        }
    }

    /// Level in dB at `ms` after the note's first sample: a linear fall in dB
    /// after the attack (first at the hold rate for the hold time).
    static func levelDB(_ n: Note, atMs ms: Double) -> Double {
        let t = max(0, ms - n.attackMs)
        let held = min(t, n.holdMs)
        return -(held * n.holdDBPerMs + (t - held) * n.decayDBPerMs)
    }

    static func durationMs(_ n: Note) -> Double {
        n.startMs + n.attackMs + n.holdMs + (-endDB - n.holdMs * n.holdDBPerMs) / n.decayDBPerMs
    }

    /// One note at `ms` from the tone's start: raised-cosine fade-in, no pitch glide.
    static func value(_ n: Note, atMs total: Double) -> Double {
        let ms = total - n.startMs
        guard ms >= 0, ms <= durationMs(n) - n.startMs else { return 0 }
        let seconds = ms / 1000
        var value = sin(2 * .pi * n.base * seconds)
        for p in n.partials {
            value += pow(10, (p.levelDB - p.extraDecayDBPerMs * ms) / 20) * sin(2 * .pi * n.base * p.multiple * seconds)
        }
        let fade = ms < n.attackMs ? 0.5 - 0.5 * cos(.pi * ms / n.attackMs) : 1
        return value * fade * pow(10, levelDB(n, atMs: ms) / 20)
    }

    /// Mono samples in -1...1 whose peak is the tone's share of full scale.
    public static func samples(_ tone: Tone, sampleRate: Double = 44100) -> [Float] {
        let r = recipe(tone)
        let count = Int((r.notes.map(durationMs).max() ?? 0) / 1000 * sampleRate)
        let raw = (0..<count).map { n -> Double in
            let ms = Double(n) / sampleRate * 1000
            return r.notes.reduce(0) { $0 + value($1, atMs: ms) }
        }
        let top = raw.map(abs).max() ?? 1
        return raw.map { Float($0 / top * r.peak) }
    }

    /// A 16-bit mono WAV file, for the edge to play.
    public static func wav(_ tone: Tone, sampleRate: Int = 44100) -> Data {
        let samples = samples(tone, sampleRate: Double(sampleRate))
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

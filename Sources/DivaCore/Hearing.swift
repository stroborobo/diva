// What the recognizer hears and what Diva shows, without audio devices or
// model: driven alike by Sources/Diva/Recognizer.swift and probe/windowed,
// so a replayed recording goes through the same steps as the microphone.
import Foundation

public enum Audio {
    /// Samples per second of everything Diva records, rates and decodes (what
    /// the VAD and the model take).
    public static let sampleRate = 16_000
}

/// Which audio reaches the recognizer: speech, plus short silences. A voice
/// activity detector rates each chunk; the caller feeds its probability back.
///
/// Long pauses are cut out, so the recognizer never hears a long silence: it
/// does not read the speech after a pause as a new sentence (no capital), it
/// is not decoded on silence or noise again and again (no flicker), and the
/// context kept before a seam is speech, not silence.
public struct Speech: Equatable, Sendable {
    /// 256 ms at 16 kHz, the chunk FluidAudio's VAD rates.
    public static let chunkSamples = 4096
    /// A chunk counts as speech from this probability on (Silero's usual
    /// value; probe/vad).
    public static let threshold: Float = 0.5
    /// Silence chunks kept after speech: the recognizer needs a little
    /// silence to close the last word.
    static let hangover = 2
    // A soft onset may rate below the threshold, so the last silence chunk
    // past the hangover is kept as preroll (at most one chunk: see `held`).

    /// Samples not yet rated.
    private var pending: [Float] = []
    /// The one silence chunk before speech, kept back as preroll.
    private var held: [Float]?
    /// Silence chunks since the last speech chunk; at the start no speech
    /// came before, so leading silence counts as long.
    private var silence = Speech.hangover
    public private(set) var speechChunks = 0

    public init() {}

    public var seconds: Double { Double(speechChunks * Self.chunkSamples) / Double(Audio.sampleRate) }

    public mutating func append(_ samples: [Float]) { pending += samples }

    /// The next chunk to rate, once it is complete.
    public var nextChunk: [Float]? { pending.count >= Self.chunkSamples ? Array(pending.prefix(Self.chunkSamples)) : nil }

    /// Rates `nextChunk`; returns the samples to pass on to the recognizer.
    public mutating func rated(probability: Float) -> [Float] {
        guard let chunk = nextChunk else { return [] }
        pending.removeFirst(Self.chunkSamples)
        if probability >= Self.threshold {
            defer { held = nil; silence = 0; speechChunks += 1 }
            return (held ?? []) + chunk
        }
        silence += 1
        if silence <= Self.hangover { return chunk }
        held = chunk
        return []
    }

    /// At the stop: the samples not rated yet, short of a chunk, go on as
    /// they are; they may hold the last word. Without any speech before them
    /// they are not passed on: the recognizer made "Thank you." of a 0.2 s
    /// press without a word (spec 0.4.4).
    public mutating func flush() -> [Float] {
        defer { pending = [] }
        return speechChunks > 0 ? pending : []
    }
}

/// The marked text shown changes only when `Steady.agreeing` decodes in a
/// row agree on the change (spec config `steady_decodes`): a word that one decode hears in noise and the
/// next loses again never shows.
struct Steady: Equatable, Sendable {
    static let agreeing = 3
    private var history: [[String]] = []
    private(set) var shown: [String] = []

    mutating func update(_ words: [String]) -> [String] {
        history = Array((history + [words]).suffix(Self.agreeing))
        guard history.count == Self.agreeing else { return shown }
        // Agreed: the words every decode in the window starts with. Words
        // shown beyond them stay until the decodes agree on something else.
        let agreed = history.dropFirst().reduce(history[0]) { common, next in
            Array(zip(common, next).prefix { $0 == $1 }.map(\.0))
        }
        if history.allSatisfy({ $0 == words }) || !shown.starts(with: agreed) { shown = agreed }
        return shown
    }

    /// `words` were confirmed: they leave the marked text. When the shown
    /// text did not start with them, the rest after them is shown at once;
    /// an empty mark until three decodes agree would flicker too.
    mutating func confirmed(_ words: [String], rest: [String]) {
        let drop = { (ws: [String]) in ws.starts(with: words) ? Array(ws.dropFirst(words.count)) : nil }
        history = history.compactMap(drop)
        shown = drop(shown) ?? rest
    }
}

/// One dictation: audio in, the segment to decode out, decodes in, the text
/// to commit and to show out.
public struct Hearing: Equatable, Sendable {
    /// Below a third of a second there is nothing worth decoding.
    public static let minimumSamples = 5_333
    /// At the stop, a segment shorter than 0.1 s is not decoded again.
    public static let minimumFinalSamples = 1_600
    /// Silence appended to the last segment at the stop, in seconds: the
    /// recognizer may drop a last word that ends right at the end of the
    /// audio, and silence after it lets it close the word. Two lengths give
    /// two slightly different inputs, in case one decode skips a phrase.
    public static let trailingSilenceSeconds = [1.0, 1.5]

    public private(set) var speech = Speech()
    public private(set) var windowing = Windowing()
    /// The speech since the last confirmed word, with its context.
    public private(set) var segment: [Float] = []
    /// Samples of `segment` the last decode covered.
    private var decoded = 0
    private var steady = Steady()

    public init() {}

    public mutating func append(_ samples: [Float]) { speech.append(samples) }
    public var nextChunk: [Float]? { speech.nextChunk }
    public mutating func rated(probability: Float) { segment += speech.rated(probability: probability) }
    /// At the stop, before the last decodes.
    public mutating func flush() { segment += speech.flush() }

    /// A decode is due only when new speech arrived since the last one.
    public var due: Bool { segment.count >= Self.minimumSamples && segment.count > decoded }

    /// One decode of the first `count` samples of `segment`; returns the
    /// confirmed text and the marked text to show.
    public mutating func decoded(_ words: [Word], count: Int) -> (confirmed: String, marked: String) {
        let before = windowing.confirmed.count
        let drop = Int(windowing.update(words: words, segmentDuration: Double(count) / Double(Audio.sampleRate)) * Double(Audio.sampleRate))
        segment.removeFirst(min(drop, segment.count))
        decoded = max(0, count - drop)
        let newly = windowing.confirmed.dropFirst(before).map(\.text)
        if !newly.isEmpty { steady.confirmed(newly, rest: windowing.volatile.map(\.text)) }
        let shown = steady.update(windowing.volatile.map(\.text))
        return (windowing.text.confirmed, Self.marked(shown, after: windowing.text.confirmed))
    }

    /// The last decodes, of the whole segment with silence after it.
    public mutating func finish(decodes: [[Word]]) -> String {
        windowing.finish(decodes: decodes)
        let t = windowing.text
        return t.confirmed + t.marked
    }

    /// The marked text starts with the space that joins it to the confirmed text.
    static func marked(_ words: [String], after confirmed: String) -> String {
        let v = words.joined(separator: " ")
        return (confirmed.isEmpty || v.isEmpty ? "" : " ") + v
    }
}

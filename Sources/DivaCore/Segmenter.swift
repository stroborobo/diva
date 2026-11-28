// How a long dictation stays cheap: only the audio since the last confirmed
// word is decoded again and again. Once that segment is long enough, the
// words that ended well before its end are confirmed and the audio up to
// the end of the last of them is dropped.
import Foundation

public struct Word: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public init(text: String, start: Double, end: Double) {
        self.text = text; self.start = start; self.end = end
    }
}

public struct Confirmation: Equatable, Sendable {
    public var words: [Word]
}

public enum Segmenter {
    /// Segment length from which words get confirmed.
    public static let confirmAfter = 8.0
    /// The newest audio stays volatile: the recognizer may still change it.
    public static let volatileTail = 3.0
    /// A gap this long between two words counts as a pause.
    public static let pause = 0.1

    public static func confirmation(words: [Word], segmentDuration: Double) -> Confirmation? {
        guard segmentDuration >= confirmAfter else { return nil }
        let stable = Array(words.prefix { $0.end <= segmentDuration - volatileTail })
        guard let fallback = stable.indices.last else { return nil }
        // Cut in a pause when there is one, so the next decode doesn't start inside a word.
        let cut = stable.indices.last { words[$0 + 1 < words.count ? $0 + 1 : $0].start - words[$0].end >= pause }
            ?? fallback
        return Confirmation(words: Array(stable[...cut]))
    }

    public static func join(_ words: [Word]) -> String { words.map(\.text).joined(separator: " ") }
}

/// The windowing of one dictation, without audio or model: fed with each
/// decode of the current segment, it says how much audio to drop and what
/// is confirmed and still marked.
///
/// The segment keeps `context` seconds of confirmed audio before the cut and
/// decodes them again. The recognizer then reads the new words as the middle
/// of a sentence (no capital after the seam), and a word cut in two is heard
/// whole. Words whose middle lies in that context were confirmed already and
/// are dropped, so no word is written twice.
///
/// Now and then a decode skips a whole phrase, sometimes two decodes in a
/// row; confirming such a decode would drop that audio for good. So a word
/// is confirmed only when two decodes in a row agree on it, and never from a
/// decode with clearly fewer words than an earlier one of the same audio
/// (the audio only grows, so the words should too).
public struct Windowing: Equatable, Sendable {
    /// Confirmed audio kept before each cut. Hearing passes speech only, so
    /// this is about the last 3 s of speech before the seam.
    public static let context = 3.0

    public private(set) var confirmed: [Word] = []
    public private(set) var volatile: [Word] = []
    /// Seconds at the start of the segment that are only context.
    public private(set) var contextSeconds = 0.0
    /// How many times words were confirmed and audio dropped.
    public private(set) var windows = 0
    /// The new words of the decode before, to agree with.
    private var previous: [Word] = []
    /// Where the last confirmed word ends, in the segment's times.
    private var confirmedEnd = 0.0
    /// The most new words any decode found since the last cut.
    private var most = 0
    /// The first word after the last seam as the decode that cut wrote it,
    /// with the speech before it heard.
    private var seamWord: Word?
    /// Fewer words than `most` by more than this marks a skipping decode;
    /// a good decode may merge a word or two.
    static let skipTolerance = 2
    /// How far the times of the same word move between two decodes: up to
    /// two frames of 0.08 s were measured (probe/windowed).
    static let shift = 0.2

    public init() {}

    /// One decode of the whole segment (times from the segment's start).
    /// Returns the seconds to drop from the segment's start.
    public mutating func update(words: [Word], segmentDuration: Double) -> Double {
        let new = lowered(fresh(words))
        let before = previous
        let agreed = zip(new, before).prefix { Self.same($0, $1) }.count
        previous = new
        volatile = new
        let skipped = new.count < most - Self.skipTolerance
        most = max(most, new.count)
        let shifted = new.map { Word(text: $0.text, start: $0.start - contextSeconds, end: $0.end - contextSeconds) }
        guard let c = Segmenter.confirmation(words: shifted, segmentDuration: segmentDuration - contextSeconds)
        else { return 0 }
        let n = min(c.words.count, agreed)
        guard n > 0, !skipped else { return 0 }
        let rest = Array(new.dropFirst(n))
        confirmed += new.prefix(n)
        volatile = rest
        let lastEnd = new[n - 1].end
        let seam = Self.seam(after: n, new: new, before: before)
        let drop = max(0, seam - Self.context)
        contextSeconds = seam - drop
        confirmedEnd = lastEnd - drop
        previous = rest.map { Word(text: $0.text, start: $0.start - drop, end: $0.end - drop) }
        most = rest.count
        seamWord = rest.first
        windows += 1
        return drop
    }

    /// Where the segment is cut after its first `n` words were confirmed. The
    /// seam lies halfway to the next word: the recognizer's end times are
    /// early, so a seam at the end lets the next decode hear the last word
    /// again. The next word is the earlier of both decodes', so one decode
    /// that skipped a word cannot put the seam past it.
    private static func seam(after n: Int, new: [Word], before: [Word]) -> Double {
        let lastEnd = new[n - 1].end
        let next = [new, before].compactMap { $0.count > n ? $0[n].start : nil }.min()
        return next.map { max(lastEnd, (lastEnd + $0) / 2) } ?? lastEnd
    }

    /// The last decodes, of all audio left at the stop: the one with the most
    /// new words becomes the final rest. When every one of them skipped a
    /// phrase, the marked text so far has more words and stays.
    public mutating func finish(decodes: [[Word]]) {
        volatile = (decodes.map { lowered(fresh($0)) } + [volatile]).max { $0.count < $1.count } ?? volatile
    }

    /// Confirmed text, and the marked text with the space that joins it.
    public var text: (confirmed: String, marked: String) {
        let c = Segmenter.join(confirmed)
        let v = Segmenter.join(volatile)
        return (c, (c.isEmpty || v.isEmpty ? "" : " ") + v)
    }

    /// The words after the context. A first word that is the last confirmed
    /// word again and starts no later than `shift` after that one ends was
    /// heard twice; a word said twice starts later. The limit: a word said
    /// twice without a pause right at a seam is written once.
    private func fresh(_ words: [Word]) -> [Word] {
        let new = words.filter { ($0.start + $0.end) / 2 >= contextSeconds }
        if let first = new.first, let last = confirmed.last, Self.same(first, last),
           first.start < confirmedEnd + Self.shift {
            return Array(new.dropFirst())
        }
        return new
    }

    /// A decode that starts at a seam may read its first word as a sentence
    /// start. That capital is undone, but only when the decode that cut,
    /// which heard the speech before the word, wrote the same word in lower
    /// case and the confirmed text ends no sentence. A word the model always
    /// writes with a capital (a German noun) keeps it.
    private func lowered(_ new: [Word]) -> [Word] {
        guard let first = new.first, let seamWord, Self.same(first, seamWord),
              seamWord.text.first?.isLowercase == true, first.text.first?.isUppercase == true,
              let end = confirmed.last?.text.last, !".?!:".contains(end) else { return new }
        var out = new
        out[0].text = first.text.prefix(1).lowercased() + first.text.dropFirst()
        return out
    }

    /// The same word in two decodes; case and punctuation may change.
    private static func same(_ a: Word, _ b: Word) -> Bool {
        let bare = { (w: Word) in w.text.trimmingCharacters(in: .punctuationCharacters).lowercased() }
        return bare(a) == bare(b)
    }
}

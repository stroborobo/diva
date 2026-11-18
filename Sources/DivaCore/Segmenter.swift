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
    /// Seconds into the segment after which audio is kept.
    public var cutTime: Double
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
        return Confirmation(words: Array(stable[...cut]), cutTime: stable[cut].end)
    }

    public static func join(_ words: [Word]) -> String { words.map(\.text).joined(separator: " ") }
}

// The spoken keyword that makes a dictation translate (spec 0.2.0).
import Foundation

/// The language a dictation is translated into after the keyword (`translation_target`).
public let translationTarget = "fr"

/// Checks the first shown text of one dictation for the keyword and keeps it
/// out of every recognition after that.
public struct KeywordGate: Sendable {
    public struct Result: Equatable, Sendable {
        public var confirmed: String
        public var volatile: String
        /// True only for the recognition that carried the keyword.
        public var keywordHeard: Bool
    }

    private var checked = false
    private var heard = false

    public init() {}

    static let keywords = ["french", "französisch"]

    /// The text after a leading keyword, or nil without one. The keyword is a
    /// whole word; whitespace and punctuation after it go too.
    static func afterKeyword(_ text: String) -> String? {
        let body = text.drop { $0.isWhitespace }
        guard let word = keywords.first(where: { body.lowercased().hasPrefix($0) }) else { return nil }
        let rest = body.dropFirst(word.count)
        if let next = rest.first, next.isLetter || next.isNumber { return nil }
        return String(rest.drop { $0.isWhitespace || $0.isPunctuation })
    }

    /// `speechHeard` as in the spec's TextRecognized. Only the first text that
    /// would be shown is checked; later texts lose the keyword only if it was found.
    public mutating func filter(confirmed: String, volatile: String, speechHeard: Double) -> Result {
        if !heard {
            let all = confirmed + volatile
            // Not yet a first shown text: too little speech, or nothing but blanks.
            guard !checked, speechHeard >= firstTextAfterSpeech, !all.allSatisfy(\.isWhitespace) else {
                return Result(confirmed: confirmed, volatile: volatile, keywordHeard: false)
            }
            checked = true
            heard = Self.afterKeyword(all) != nil
            guard heard else { return Result(confirmed: confirmed, volatile: volatile, keywordHeard: false) }
            return split(confirmed, volatile, keywordHeard: true)
        }
        return split(confirmed, volatile, keywordHeard: false)
    }

    /// `text` without the keyword once it was heard; unchanged before, or when the
    /// recognizer no longer starts with it.
    public func stripped(_ text: String) -> String {
        heard ? (Self.afterKeyword(text) ?? text) : text
    }

    private func split(_ confirmed: String, _ volatile: String, keywordHeard: Bool) -> Result {
        let all = confirmed + volatile
        guard let rest = KeywordGate.afterKeyword(all) else {
            return Result(confirmed: confirmed, volatile: volatile, keywordHeard: keywordHeard)
        }
        let cut = all.count - rest.count
        let fromConfirmed = min(cut, confirmed.count)
        return Result(confirmed: String(confirmed.dropFirst(fromConfirmed)),
                      volatile: String(volatile.dropFirst(cut - fromConfirmed)),
                      keywordHeard: keywordHeard)
    }
}

/// Which live translation runs next: one runner at a time per dictation, and
/// only the newest text waits. A pending request always gets a runner, and a
/// request of a newer dictation is never dropped by an older runner.
public struct TranslationQueue: Sendable {
    public struct Job: Equatable, Sendable {
        public var dictation: Int
        public var target: String
        public var text: String

        public init(dictation: Int, target: String, text: String) {
            self.dictation = dictation
            self.target = target
            self.text = text
        }
    }

    private var pending: Job?
    private var runner: Int?

    public init() {}

    /// Stores the job as the newest; true when the caller must start a runner for its dictation.
    public mutating func request(_ job: Job) -> Bool {
        pending = job
        if runner == job.dictation { return false }
        runner = job.dictation
        return true
    }

    /// The runner of `dictation` asks for its next job; nil ends that runner
    /// (a runner that another dictation replaced just ends).
    public mutating func next(for dictation: Int) -> Job? {
        guard runner == dictation else { return nil }
        if let job = pending, job.dictation == dictation {
            pending = nil
            return job
        }
        runner = nil
        return nil
    }
}

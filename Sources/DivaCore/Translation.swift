// Voice commands and the translation keyword (spec 0.3.0), recognised in the
// first shown text of a dictation. Pure text work: no recogniser, no macOS.
import Foundation

public enum TranslationCommand: Equatable, Sendable { case once, always, keywordsOn, off }

/// A translation mode, switched on by a voice command and valid in one app
/// only; held in memory.
public struct TranslationMode: Equatable, Sendable {
    public var bundleID: String?
    /// Fixed target language; nil: keyword mode (a language name at the start decides).
    public var target: String?

    public init(bundleID: String?, target: String?) {
        self.bundleID = bundleID
        self.target = target
    }
}

/// English language names to the codes of Apple's Translation framework.
public enum Languages {
    public static let codes: [String: String] = [
        "arabic": "ar", "chinese": "zh-Hans", "dutch": "nl", "english": "en", "french": "fr",
        "german": "de", "hindi": "hi", "indonesian": "id", "italian": "it", "japanese": "ja",
        "korean": "ko", "polish": "pl", "portuguese": "pt", "russian": "ru", "spanish": "es",
        "thai": "th", "turkish": "tr", "ukrainian": "uk", "vietnamese": "vi",
    ]

    /// "FR" for "fr", "ZH" for "zh-Hans": what the placeholder shows.
    public static func display(_ code: String) -> String {
        String(code.prefix { $0 != "-" }).uppercased()
    }
}

/// The wake word "Diva" plus a translation phrase, as a small grammar.
public enum VoiceCommand {
    public enum Parse: Equatable, Sendable {
        /// The text does not start with the wake word.
        case notCommand
        /// The wake word and a start that could still grow into a command.
        case incomplete
        /// Only the start of a wake word ("Di"): could still become one.
        case growingWake
        /// A wake form and something that is no command, with a core word in a short
        /// text (spec 0.4.9); any other text with a wake form is `notCommand`.
        case notUnderstood
        /// `rest` is the text after the command words: the dictation.
        case command(TranslationCommand, language: String?, rest: String)
    }

    /// Two-word forms of the wake word (the German model splits it), after "die".
    static let splitWakeWords: Set<String> = ["war", "word"]

    /// The wake word as the recognizer writes it; the build adds the forms it sees.
    static let wakeWords: Set<String> = ["diva", "deva", "diwa", "diba", "dewa", "deewa", "dieva", "diver"]

    /// `word` is normalised; `raw` is as heard, for words still being spoken.
    struct Token { var word: String; var raw: String; var end: String.Index }

    /// Every verb of a command, which the recognizer also writes in the past
    /// tense when the t or d at the word boundary swallows the next sound
    /// ("Diva, always translated to French", "Diva Stopped Translating").
    static let verbs: [String: String] = [
        "translate": "translated", "stop": "stopped", "switch": "switched", "turn": "turned",
        "keep": "kept", "start": "started", "enable": "enabled", "disable": "disabled",
    ]

    /// Words the recognizer writes for another: "into" for "to", German "an" for
    /// "on", "aus" and "auf" for "off" (spec 0.4.3), "of" for "off" (seen in the
    /// recordings of 30 November), and the past tense of each command verb (spec 0.4.8).
    static let aliases: [String: String] =
        ["into": "to", "an": "on", "aus": "off", "auf": "off", "of": "off"]
        .merging(verbs.map { ($0.value, $0.key) }) { a, _ in a }

    /// Runs of letters, lowercased; aliases count as their word, "please" is dropped.
    static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        var i = text.startIndex
        while i < text.endIndex {
            guard text[i].isLetter else { i = text.index(after: i); continue }
            var j = i
            while j < text.endIndex, text[j].isLetter { j = text.index(after: j) }
            let raw = text[i..<j].lowercased()
            result.append(Token(word: aliases[raw] ?? raw, raw: raw, end: j))
            i = j
        }
        return result
    }

    private enum Slot { case word([String]), language }
    private static let translate: Slot = .word(["translate", "translating", "translation", "translates", "translated"])
    private static func w(_ words: String...) -> Slot { .word(words) }

    private static let patterns: [(TranslationCommand, [Slot])] = [
        (.once, [translate, .word(["this", "that", "it"]), w("to"), .language]),
        (.once, [translate, w("to"), .language]),
        (.once, [w("in"), .language]),
        (.always, [w("always"), translate, w("to"), .language]),
        (.always, [translate, w("everything"), w("to"), .language]),
        (.always, [w("keep"), translate, w("to"), .language]),
        (.always, [w("from"), w("now"), w("on"), translate, w("to"), .language]),
        (.always, [w("switch"), w("to"), .language]),
        (.keywordsOn, [translate, w("on")]),
        (.keywordsOn, [w("turn"), w("on"), translate]),
        (.keywordsOn, [w("turn"), translate, w("on")]),
        (.keywordsOn, [w("start"), translate]),
        (.keywordsOn, [w("enable"), translate]),
        (.off, [translate, w("off")]),
        (.off, [w("turn"), w("off"), translate]),
        (.off, [w("turn"), translate, w("off")]),
        (.off, [w("stop"), translate]),
        (.off, [translate, w("stop")]),
        (.off, [w("disable"), translate]),
        (.off, [w("no"), w("more"), translate]),
    ]

    private enum Match { case complete(language: String?, used: Int), prefix, none }

    /// The last word heard may be unfinished ("trans"): it could still grow into one of the options.
    private static func growing(_ word: String, in options: [String], last: Bool) -> Bool {
        // "to" is also heard as "into", "on" as "an", "off" as "aus" or "auf".
        last && (options + aliases.filter { options.contains($0.value) }.keys).contains { $0.hasPrefix(word) }
    }

    private static func match(_ slots: [Slot], _ words: ArraySlice<Token>) -> Match {
        var language: String?
        for (n, slot) in slots.enumerated() {
            guard n < words.count else { return .prefix }
            let token = words[words.startIndex + n]
            let word = token.word
            switch slot {
            case let .word(options):
                if !options.contains(word) {
                    return growing(token.raw, in: options, last: n == words.count - 1) ? .prefix : .none
                }
            case .language:
                guard let code = Languages.codes[word] else {
                    return growing(token.raw, in: Array(Languages.codes.keys), last: n == words.count - 1) ? .prefix : .none
                }
                language = code
            }
        }
        return .complete(language: language, used: slots.count)
    }

    /// What follows `end`, without the blanks and punctuation that join it to the command.
    /// A "please" right after the command belongs to it.
    static func rest(of text: String, after end: String.Index) -> String {
        var tail = text[end...]
        let lead = tail.prefix { !$0.isLetter }
        let afterLead = tail.dropFirst(lead.count)
        let word = afterLead.prefix { $0.isLetter }
        if lead.allSatisfy({ $0.isWhitespace || $0.isPunctuation }), word.lowercased() == "please" {
            tail = afterLead.dropFirst(word.count)
        }
        return String(tail.drop { $0.isWhitespace || $0.isPunctuation })
    }

    public static func parse(_ text: String) -> Parse {
        let all = tokens(text).filter { $0.word != "please" }
        guard let first = all.first else { return .notCommand }
        if all.count == 1, !wakeWords.contains(first.word), wakeWords.contains(where: { $0.hasPrefix(first.raw) }),
           text[first.end...].allSatisfy({ !$0.isLetter }) {
            return .growingWake
        }
        let split = first.word == "die" && all.count >= 2 && splitWakeWords.contains(all[1].word)
        // "Die" or "Die wa" alone may still become "Die war"/"Die word"; a German sentence goes on as text.
        if first.word == "die", !split,
           all.count == 1 || (all.count == 2 && splitWakeWords.contains { $0.hasPrefix(all[1].raw) }),
           text[all[all.count - 1].end...].allSatisfy({ !$0.isLetter }) {
            return .growingWake
        }
        guard wakeWords.contains(first.word) || split else { return .notCommand }
        let words = all.dropFirst(split ? 2 : 1)
        guard !words.isEmpty else { return split ? .growingWake : .incomplete }
        var couldGrow = false
        for (command, slots) in patterns {
            switch match(slots, words) {
            case let .complete(language, used):
                let end = words[words.startIndex + used - 1].end
                return .command(command, language: language, rest: rest(of: text, after: end))
            case .prefix: couldGrow = true
            case .none: break
            }
        }
        if couldGrow || growsIntoCoreWord(all.last!, text: text) { return .incomplete }
        return failsAsCommand(all, wakeTokens: split ? 2 : 1) ? .notUnderstood : .notCommand
    }

    /// A word that is a core word: it starts with "translat" or names a language.
    private static func isCore(_ word: String) -> Bool {
        word.hasPrefix("translat") || Languages.codes[word] != nil
    }

    /// The last word heard may still become a core word.
    private static func growsIntoCoreWord(_ last: Token, text: String) -> Bool {
        guard !isCore(last.word), text[last.end...].allSatisfy({ !$0.isLetter }) else { return false }
        return "translat".hasPrefix(last.raw) || Languages.codes.keys.contains { $0.hasPrefix(last.raw) }
    }

    /// Short: at most this many words, the wake form counting as one (spec 0.4.9).
    static let failedCommandWords = 6

    private static func failsAsCommand(_ all: [Token], wakeTokens: Int) -> Bool {
        all.count - wakeTokens + 1 <= failedCommandWords && all.dropFirst(wakeTokens).contains { isCore($0.word) }
    }

    /// At stop: a text that starts with a wake form and is no command is a failed
    /// command only with a core word and a short text, else ordinary text.
    public static func failsAtStop(_ text: String) -> Bool {
        let all = tokens(text).filter { $0.word != "please" }
        guard let first = all.first else { return false }
        let split = first.word == "die" && all.count >= 2 && splitWakeWords.contains(all[1].word)
        guard wakeWords.contains(first.word) || split else { return false }
        return failsAsCommand(all, wakeTokens: split ? 2 : 1)
    }

    /// A language name as the first word (keyword mode): its code and the rest.
    public static func keyword(_ text: String) -> (language: String, rest: String)? {
        guard let first = tokens(text).first, let code = Languages.codes[first.word] else { return nil }
        return (code, String(text[first.end...].drop { $0.isWhitespace || $0.isPunctuation }))
    }
}

/// Checks the first shown text of one dictation for a command or keyword and
/// keeps those words out of every recognition after that.
public struct VoiceGate: Sendable {
    public enum Found: Equatable, Sendable {
        case command(TranslationCommand, language: String?)
        case notUnderstood
        case keyword(language: String)
    }

    public struct Result: Equatable, Sendable {
        public var confirmed: String
        public var volatile: String
        public var found: Found?
        /// The text could still grow into a command, or is not the first shown text yet: show nothing.
        public var hold: Bool
    }

    private enum Strip { case none, command, keyword }

    private let keywordMode: Bool
    private var checked = false
    private var stripping = Strip.none
    /// Characters the command words or keyword took at the start, as first heard.
    private var stripCut = 0

    public init(keywordMode: Bool) { self.keywordMode = keywordMode }

    private func analyse(_ text: String) -> (found: Found?, rest: String?, hold: Bool, strip: Strip, partialWake: Bool) {
        switch VoiceCommand.parse(text) {
        case .incomplete: return (nil, nil, true, .none, false)
        case .growingWake: return (nil, nil, true, .none, true)
        case .notUnderstood: return (.notUnderstood, nil, false, .none, false)
        case let .command(c, l, rest): return (.command(c, language: l), rest, false, .command, false)
        case .notCommand:
            if keywordMode, let k = VoiceCommand.keyword(text) { return (.keyword(language: k.language), k.rest, false, .keyword, false) }
            return (nil, nil, false, .none, false)
        }
    }

    /// `speechHeard` as in the spec's TextRecognized.
    public mutating func filter(confirmed: String, volatile: String, speechHeard: Double) -> Result {
        let all = confirmed + volatile
        if stripping != .none { return split(confirmed, volatile, rest: stripped(all), found: nil) }
        guard !checked else { return Result(confirmed: confirmed, volatile: volatile, found: nil, hold: false) }
        guard speechHeard >= firstTextAfterSpeech, !all.allSatisfy(\.isWhitespace) else {
            return Result(confirmed: confirmed, volatile: volatile, found: nil, hold: true)
        }
        let a = analyse(all)
        if a.hold { return Result(confirmed: confirmed, volatile: volatile, found: nil, hold: true) }
        checked = true
        stripping = a.strip
        stripCut = max(0, all.count - (a.rest ?? all).count)
        return split(confirmed, volatile, rest: stripped(all), found: a.found)
    }

    /// At stop the final text decides when nothing was checked yet; a start
    /// that could still have grown is no command.
    public mutating func finish(_ text: String) -> Found? {
        guard !checked, !text.allSatisfy(\.isWhitespace) else { return nil }
        checked = true
        let a = analyse(text)
        // A lone "Di" is a short dictation, not a command.
        if a.hold { return !a.partialWake && VoiceCommand.failsAtStop(text) ? .notUnderstood : nil }
        stripping = a.strip
        stripCut = max(0, text.count - (a.rest ?? text).count)
        return a.found
    }

    /// `text` without the command words or keyword once they were found. The
    /// words are looked for in `text` as it is now: the characters they took
    /// when first heard do not fit a text that punctuates or spells them
    /// differently (30 Nov: "Diva translation aus" became "Diva, translation
    /// aus." and left "s."). Only when they no longer parse, the characters
    /// taken when first heard are cut, so a revised recognition cannot let
    /// them leak.
    public func stripped(_ text: String) -> String {
        switch stripping {
        case .none: return text
        case .command:
            if case let .command(_, _, rest) = VoiceCommand.parse(text) { return rest }
        case .keyword:
            if let k = VoiceCommand.keyword(text) { return k.rest }
        }
        return String(text.dropFirst(stripCut).drop { $0.isWhitespace || $0.isPunctuation })
    }

    private func split(_ confirmed: String, _ volatile: String, rest: String, found: Found?) -> Result {
        let all = confirmed + volatile
        let cut = max(0, all.count - rest.count)
        let fromConfirmed = min(cut, confirmed.count)
        return Result(confirmed: String(confirmed.dropFirst(fromConfirmed)),
                      volatile: String(volatile.dropFirst(cut - fromConfirmed)), found: found, hold: false)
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

import AVFoundation
import Foundation

// Usage:
//   asr-bench [--engines apple,dictation,whisper,parakeet,nemotron] [--lang en|de] [--out DIR]
//   asr-bench [--words FILE] ...   one term per line, given to every engine
//     (apple ignores it: Apple reads word lists only in dictation)
//   asr-bench [--prompt TEXT] ...  Whisper only: free text read as what came before
//   asr-bench [--boost N] ...      Nemotron only: word list bonus per token (default 4.5)
//   asr-bench replay FILE.wav... [--fast] [same options]   one utterance per file;
//     --fast skips the live pace: right for final texts, wrong for timings
// Live: space starts an utterance, space again ends it, q quits.

struct Options {
    var replay: [URL] = []
    var words: String?
    var fast = false
    var prompt: String?
    var boost: Float?
    var engines = ["nemotron", "parakeet", "whisper", "apple"]
    var lang = Lang.en // in game the author dictates English
    var out = "testdata/asr-bench"

    static func parse(_ args: [String]) throws -> Options {
        var options = Options()
        var rest = args[...]
        while let arg = rest.popFirst() {
            switch arg {
            case "replay":
                while let path = rest.first, !path.hasPrefix("--") {
                    options.replay.append(URL(fileURLWithPath: path))
                    rest.removeFirst()
                }
                if options.replay.isEmpty { throw BenchError("replay needs .wav files") }
            case "--prompt":
                guard let value = rest.popFirst() else { throw BenchError("--prompt needs text") }
                options.prompt = value
            case "--boost":
                guard let value = rest.popFirst(), let number = Float(value), number > 0
                else { throw BenchError("--boost needs a positive number") }
                options.boost = number
            case "--fast":
                options.fast = true
            case "--words":
                guard let value = rest.popFirst() else { throw BenchError("--words needs a file") }
                options.words = value
            case "--engines":
                guard let list = rest.popFirst() else { throw BenchError("--engines needs a list") }
                options.engines = list.split(separator: ",").map(String.init)
            case "--lang":
                guard let value = rest.popFirst(), let lang = Lang(rawValue: value)
                else { throw BenchError("--lang needs en or de") }
                options.lang = lang
            case "--out":
                guard let value = rest.popFirst() else { throw BenchError("--out needs a folder") }
                options.out = value
            default:
                throw BenchError("unknown argument \(arg)")
            }
        }
        return options
    }
}

/// One language for all engines: a fixed language beats detection for
/// Whisper (it drifts) and picks Nemotron's per-language model.
enum Lang: String {
    case en, de
    var locale: String { self == .en ? "en-US" : "de-DE" }
}

// MARK: - Board: what each engine shows, the screen and the log

actor Board {
    struct Row { var stable = ""; var volatile = ""; var final = false; var updates = 0; var firstText: Double? }

    private let order: [String]
    private var rows: [String: Row] = [:]
    private var status = ""
    private var utterance = 0
    private var started = Date()
    private var dirty = true
    private let log: FileHandle

    init(order: [String], logURL: URL) throws {
        self.order = order
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        log = try FileHandle(forWritingTo: logURL)
    }

    func begin(_ number: Int) {
        utterance = number
        started = Date()
        rows = [:]
        dirty = true
    }

    func setStatus(_ text: String) { status = text; dirty = true }

    func update(_ u: Update, at time: Date) {
        let t = time.timeIntervalSince(started)
        var row = rows[u.engine] ?? Row()
        if row.stable == u.stable, row.volatile == u.volatile, row.final == u.final { return }
        row.stable = u.stable
        row.volatile = u.volatile
        row.final = u.final
        row.updates += 1
        if row.firstText == nil, !(u.stable + u.volatile).isEmpty { row.firstText = t }
        rows[u.engine] = row
        dirty = true
        let entry: [String: Any] = ["utterance": utterance, "t": (t * 1000).rounded() / 1000, "engine": u.engine,
                                    "stable": u.stable, "volatile": u.volatile, "final": u.final]
        if let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) {
            log.write(data + Data("\n".utf8))
        }
    }

    func drawIfDirty() {
        guard dirty else { return }
        dirty = false
        let dim = "\u{1B}[2m", bold = "\u{1B}[1m", reset = "\u{1B}[0m"
        var out = "\u{1B}[H\u{1B}[2J"
        out += "\(bold)asr-bench\(reset)  utterance \(utterance)  \(status)\r\n\r\n"
        for name in order {
            let row = rows[name] ?? Row()
            let first = row.firstText.map { String(format: "first text %.1f s", $0) } ?? "no text yet"
            out += "\(bold)\(name)\(reset)\(dim)  \(first), \(row.updates) versions\(row.final ? ", final" : "")\(reset)\r\n"
            let gap = row.stable.isEmpty || row.volatile.isEmpty ? "" : " "
            out += "  \(row.stable)\(gap)\(dim)\(row.volatile)\(reset)\r\n\r\n"
        }
        out += "\(dim)space: start/stop   q: quit   grey text may still change\(reset)\r\n"
        FileHandle.standardOutput.write(Data(out.utf8))
    }
}

// MARK: - One worker per engine, so a slow engine never holds up the others

final class Worker: @unchecked Sendable {
    enum Message { case begin, samples([Float]), end(CheckedContinuation<Void, Never>) }
    let engine: any Engine
    private let continuation: AsyncStream<Message>.Continuation

    init(engine: any Engine, onError: @escaping @Sendable (String) -> Void) {
        self.engine = engine
        let (stream, continuation) = AsyncStream<Message>.makeStream()
        self.continuation = continuation
        Task {
            var failed = false // after an error the rest of this utterance is skipped
            for await message in stream {
                do {
                    switch message {
                    case .begin: failed = false; try await engine.begin()
                    case .samples(let s): if !failed { try await engine.feed(s) }
                    case .end(let done):
                        if !failed { _ = try? await engine.end() }
                        done.resume()
                    }
                } catch {
                    failed = true
                    onError("\(engine.name): \(error)")
                }
            }
        }
    }

    func send(_ message: Message) { continuation.yield(message) }
    func end() async { await withCheckedContinuation { send(.end($0)) } }
}

// MARK: - Terminal

enum Terminal {
    nonisolated(unsafe) static var saved = termios()

    static func raw() {
        tcgetattr(STDIN_FILENO, &saved)
        var t = saved
        t.c_lflag &= ~tcflag_t(ICANON | ECHO)
        tcsetattr(STDIN_FILENO, TCSANOW, &t)
        atexit { tcsetattr(STDIN_FILENO, TCSANOW, &Terminal.saved) }
        signal(SIGINT) { _ in tcsetattr(STDIN_FILENO, TCSANOW, &Terminal.saved); exit(130) }
    }

    static func keys() -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            Thread.detachNewThread {
                var byte: UInt8 = 0
                while read(STDIN_FILENO, &byte, 1) == 1 { continuation.yield(byte) }
                continuation.finish()
            }
        }
    }
}

// MARK: - Main

func makeEngine(_ key: String, lang: Lang, wordsFile: String?, prompt: String?, boost: Float?, publish: @escaping Publish) throws -> any Engine {
    let words = try wordsFile.map { try String(contentsOfFile: $0, encoding: .utf8)
        .split(whereSeparator: \.isNewline)
        // FluidAudio's list format: "term: alias, ..." and # comments; the
        // engines without alias support get the term alone
        .map { ($0.split(separator: ":", maxSplits: 1).first ?? "").trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") } } ?? []
    switch key {
    case "apple": return Apple(locale: Locale(identifier: lang.locale), dictation: false, words: words, publish: publish)
    case "dictation": return Apple(locale: Locale(identifier: lang.locale), dictation: true, words: words, publish: publish)
    case "whisper": return Engines.whisper(language: lang.rawValue, prompt: prompt ?? words.joined(separator: ", "), publish: publish)
    case "parakeet": return Engines.parakeet(wordsFile: wordsFile, publish: publish)
    case "nemotron": return Nemotron(locale: lang.locale, wordsFile: wordsFile, boost: boost, publish: publish)
    default: throw BenchError("unknown engine \(key); known: apple, dictation, whisper, parakeet, nemotron")
    }
}

func run() async throws {
    let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyy-MM-dd HHmmss"
    let dir = URL(fileURLWithPath: options.out).appendingPathComponent(stamp.string(from: Date()))
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    // Board needs the names, engines need the board: names come from a first pass.
    let probe = try options.engines.map { try makeEngine($0, lang: options.lang, wordsFile: options.words, prompt: options.prompt, boost: options.boost, publish: { _ in }).name }
    let board = try Board(order: probe, logURL: dir.appendingPathComponent("log.jsonl"))
    // stamped here, when the engine delivers, not when the board gets to it
    let publish: Publish = { update in
        let now = Date()
        Task { await board.update(update, at: now) }
    }
    let engines = try options.engines.map { try makeEngine($0, lang: options.lang, wordsFile: options.words, prompt: options.prompt, boost: options.boost, publish: publish) }

    for engine in engines {
        print("loading \(engine.name) (first run downloads the model) ...")
        let clock = ContinuousClock()
        let took = try await clock.measure { try await engine.prepare() }
        print("  ready after \(took.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))")
    }

    let workers = engines.map { engine in
        Worker(engine: engine, onError: { message in Task { await board.setStatus("error: \(message)") } })
    }
    let painter = Task {
        while !Task.isCancelled {
            await board.drawIfDirty()
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func finish(_ number: Int, _ samples: [Float]) async throws {
        await board.setStatus("finishing ...")
        await withTaskGroup(of: Void.self) { group in
            for worker in workers { group.addTask { await worker.end() } }
        }
        let wav = dir.appendingPathComponent(String(format: "%02d.wav", number))
        try Audio.write(samples, to: wav)
        await board.setStatus("done, saved \(wav.lastPathComponent)")
    }

    if !options.replay.isEmpty {
        // Replay: same pace as live, so the versions over time are comparable.
        // The log's utterance number is the file's position in the list.
        for (index, file) in options.replay.enumerated() {
            let samples = try Audio.read(file)
            await board.begin(index + 1)
            await board.setStatus("replaying \(file.lastPathComponent)")
            workers.forEach { $0.send(.begin) }
            for start in stride(from: 0, to: samples.count, by: 1600) {
                let chunk = Array(samples[start..<min(start + 1600, samples.count)])
                workers.forEach { $0.send(.samples(chunk)) }
                if !options.fast { try await Task.sleep(for: .milliseconds(100)) }
            }
            try await finish(index + 1, samples)
        }
        try await Task.sleep(for: .milliseconds(200))
        await board.drawIfDirty()
        painter.cancel()
        print("\r\nlog: \(dir.path)")
        return
    }

    final class Take: @unchecked Sendable {
        let lock = NSLock()
        var active = false
        var samples: [Float] = []
    }
    let take = Take()
    let microphone = Microphone()
    try microphone.start { chunk in
        take.lock.lock()
        defer { take.lock.unlock() }
        guard take.active else { return }
        take.samples.append(contentsOf: chunk)
        workers.forEach { $0.send(.samples(chunk)) }
    }

    Terminal.raw()
    var number = 0
    await board.setStatus("press space and speak")
    for await key in Terminal.keys() {
        switch key {
        case UInt8(ascii: " "):
            let starting = take.lock.withLock { !take.active }
            if starting {
                number += 1
                await board.begin(number)
                // .begin goes out under the lock, before any chunk of the new take
                take.lock.withLock {
                    take.samples = []
                    workers.forEach { $0.send(.begin) }
                    take.active = true
                }
                await board.setStatus("listening ...")
            } else {
                let samples = take.lock.withLock {
                    take.active = false
                    return take.samples
                }
                try await finish(number, samples)
            }
        case UInt8(ascii: "q"):
            microphone.stop()
            painter.cancel()
            print("\r\nlog: \(dir.path)\r")
            return
        default:
            break
        }
    }
}

do {
    try await run()
} catch {
    FileHandle.standardError.write(Data("asr-bench: \(error)\n".utf8))
    exit(1)
}

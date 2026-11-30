// What Sources/Diva/Recognizer.swift does (DivaCore.Hearing: VAD, windowing,
// steady marked text) fed from an audio file in real time, cut right after
// the last spoken sample as if ⇧F12 came at once. Prints each step and the
// metrics (marked-text changes, flicker, seam capitals), then checks the
// final text against the script that was spoken:
//   windowed <audio> [<script.txt>] [--quiet] [--no-pad] [--no-vad] [--fast[=<step s>]]
// --fast feeds the audio on a simulated clock, without sleeping: each decode
// advances the clock by the time it really took (or by the fixed step), an
// idle pass by 40 ms like the real loop.
// Exit 1 when a word is doubled that the script does not double, when a word
// is capitalized after a seam that the script writes in lower case, or when
// three script words in a row are lost, or the script's last two words are
// missing at the end. SEAMS=1 prints the word times at every cut.
import AVFoundation
import DivaCore
import FluidAudio

func words(_ text: String) -> [String] {
    text.split(whereSeparator: { $0.isWhitespace }).map {
        $0.trimmingCharacters(in: .punctuationCharacters)
    }.filter { !$0.isEmpty }
}

func doubled(_ ws: [String]) -> [String] {
    zip(ws, ws.dropFirst()).filter { $0.lowercased() == $1.lowercased() }.map { "\($0) \($1)" }
}

/// Words written with a capital that the script only writes in lower case,
/// and that do not follow a sentence end.
func seamCapitals(_ text: String, script: String) -> [String] {
    let lower = Set(words(script).filter { $0.first?.isLowercase == true })
    let upperInScript = Set(words(script).filter { $0.first?.isUppercase == true })
    let raw = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    var found: [String] = []
    for (i, w) in raw.enumerated() where i > 0 {
        let bare = w.trimmingCharacters(in: .punctuationCharacters)
        guard bare.first?.isUppercase == true, let prev = raw[i - 1].last, !".?!:".contains(prev) else { continue }
        if lower.contains(bare.lowercased()), !upperInScript.contains(bare) { found.append(bare) }
    }
    return found
}

/// Runs of three or more script words the text lacks, in order (longest
/// common subsequence of the lower-cased words).
func missingRuns(_ text: String, script: String) -> [String] {
    let a = words(script).map { $0.lowercased() }, b = words(text).map { $0.lowercased() }
    var l = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in stride(from: a.count - 1, through: 0, by: -1) {
        for j in stride(from: b.count - 1, through: 0, by: -1) {
            l[i][j] = a[i] == b[j] ? l[i + 1][j + 1] + 1 : max(l[i + 1][j], l[i][j + 1])
        }
    }
    var missing = [Bool](repeating: true, count: a.count)
    var i = 0, j = 0
    while i < a.count, j < b.count {
        if a[i] == b[j] { missing[i] = false; i += 1; j += 1 } else if l[i + 1][j] >= l[i][j + 1] { i += 1 } else { j += 1 }
    }
    var runs: [String] = [], run: [String] = []
    for (k, m) in missing.enumerated() {
        if m { run.append(a[k]) }
        if !m || k == a.count - 1 { if run.count >= 3 { runs.append(run.joined(separator: " ")) }; run = [] }
    }
    return runs
}

/// Samples up to the last one that is not silence: the stop comes right after the last word.
func trimmed(_ s: [Float]) -> [Float] {
    guard let last = s.lastIndex(where: { abs($0) > 0.01 }) else { return s }
    return Array(s[...last])
}

/// Flicker: a shown marked text that comes back within a second (audio time)
/// after it was replaced. Seam capitals: the first word after a cut written
/// with a capital although the word before ends no sentence.
struct Metrics {
    var history: [(t: Double, shown: String)] = []
    var changes = 0, flicker = 0
    var seams: [Int] = []

    mutating func shown(_ text: String, at t: Double) {
        guard history.last?.shown != text else { return }
        changes += 1
        if history.dropLast().contains(where: { $0.t >= t - 1 && $0.shown == text }) { flicker += 1 }
        history.append((t, text))
    }

    func seamCapitals(_ confirmed: [Word]) -> [String] {
        seams.filter { i in
            guard i > 0, i < confirmed.count, let first = confirmed[i].text.first, first.isUppercase,
                  let end = confirmed[i - 1].text.last else { return false }
            return !".?!:".contains(end)
        }.map { "\(confirmed[$0 - 1].text) \(confirmed[$0].text)" }
    }

    func report(_ confirmed: [Word]) -> String {
        "metrics: \(changes) marked-text changes, \(flicker) flicker (back within 1 s), \(seamCapitals(confirmed).count) seam capitals of \(seams.count) seams: \(seamCapitals(confirmed).joined(separator: ", "))"
    }
}

func main() async throws {
    let args = CommandLine.arguments
    guard args.count >= 2 else { print("usage: windowed <audio> [<script.txt>] [--quiet] [--no-pad]"); exit(2) }
    let quiet = args.contains("--quiet")
    // Without a script it replays a recording: prints the result next to the
    // text the app committed then (the .txt beside a Diva recording).
    let scriptPath = args.count >= 3 && !args[2].hasPrefix("--") ? args[2] : nil
    let script = try scriptPath.map { try String(contentsOfFile: $0, encoding: .utf8) }

    let models = try await AsrModels.downloadAndLoad(version: .v3)
    let asr = AsrManager()
    try await asr.loadModels(models)
    func decode(_ s: [Float]) async throws -> [Word] {
        var st = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        let r = try await asr.transcribe(s, decoderState: &st, language: nil)
        return buildWordTimings(from: r.tokenTimings ?? []).map { Word(text: $0.word, start: $0.startTime, end: $0.endTime) }
    }
    _ = try await decode([Float](repeating: 0, count: 16000))

    let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
    let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buf)
    let raw = try AudioConverter().resampleBuffer(buf)
    let audio = script == nil ? raw : trimmed(raw)

    // DivaCore.Hearing as Recognizer drives it: VAD per chunk, decode only
    // when new speech arrived. --no-vad rates every chunk as speech.
    let vad = try await VadManager()
    var vadState = await vad.makeStreamState()
    let useVad = !args.contains("--no-vad")
    var hearing = Hearing()
    var metrics = Metrics()
    var justCut = false
    var fed = 0
    let start = Date()
    let fastArg = args.first { $0.hasPrefix("--fast") }
    let fast = fastArg != nil
    let fixedStep = fastArg.flatMap { $0.split(separator: "=").dropFirst().first }.flatMap { Double($0) }
    var clock = 0.0
    // audio arrives in real time: decode whatever has "been spoken" by now
    while fed < audio.count {
        let due = min(audio.count, Int(((fast ? clock : Date().timeIntervalSince(start))) * 16_000))
        hearing.append(Array(audio[fed..<due]))
        fed = due
        while let chunk = hearing.nextChunk {
            let r = try await vad.processStreamingChunk(chunk, state: vadState)
            vadState = r.state
            hearing.rated(probability: useVad ? r.probability : 1)
        }
        guard hearing.due else {
            if fast { clock += 0.04 } else { try await Task.sleep(for: .milliseconds(40)) }
            continue
        }
        let segment = hearing.segment
        let decodeStart = Date()
        let words = try await decode(segment)
        if fast { clock += fixedStep ?? Date().timeIntervalSince(decodeStart) }
        let windowsBefore = hearing.windowing.windows
        let contextBefore = hearing.windowing.contextSeconds
        let shown = hearing.decoded(words, count: segment.count)
        let windowing = hearing.windowing
        if ProcessInfo.processInfo.environment["SEAMS"] != nil {
            let fmt = { (ws: ArraySlice<Word>) in ws.map { String(format: "%@ %.2f-%.2f", $0.text, $0.start, $0.end) }.joined(separator: " | ") }
            if justCut { print("  after cut, context \(String(format: "%.2f", contextBefore)): \(fmt(words.prefix(8)))"); justCut = false }
            if windowing.windows > windowsBefore {
                print("CUT context now \(String(format: "%.2f", windowing.contextSeconds)); last confirmed \(fmt(windowing.confirmed.suffix(3))); decode \(fmt(words.suffix(from: max(0, words.count - 12))))")
                justCut = true
            }
        }
        // the next word confirmed comes after this seam
        if windowing.windows > windowsBefore { metrics.seams.append(windowing.confirmed.count) }
        metrics.shown(shown.marked, at: Double(fed) / 16_000)
        if !quiet {
            print(String(format: "%5.2fs seg %.1fs speech %.1fs | %@ |%@", Date().timeIntervalSince(start),
                         Double(hearing.segment.count) / 16_000, hearing.speech.seconds, String(shown.confirmed.suffix(60)), shown.marked))
        }
    }
    // the stop: the last decodes of the rest, as Recognizer.finish does
    hearing.flush()
    let pads = args.contains("--no-pad") ? [0] : [16_000, 24_000]
    var decodes: [[Word]] = []
    for pad in pads { decodes.append(try await decode(hearing.segment + [Float](repeating: 0, count: pad))) }
    let final = hearing.finish(decodes: decodes)
    let windowing = hearing.windowing
    print("speech: \(String(format: "%.1f", hearing.speech.seconds)) s of \(String(format: "%.1f", Double(audio.count) / 16_000)) s")
    print(metrics.report(windowing.confirmed))
    print("final (\(windowing.windows) windows, \(String(format: "%.1f", Double(audio.count) / 16_000)) s):\n\(final)")

    guard let script else {
        let recorded = URL(fileURLWithPath: args[1]).deletingPathExtension().appendingPathExtension("txt")
        if let txt = try? String(contentsOf: recorded, encoding: .utf8),
           let line = txt.split(separator: "\n").last(where: { $0.hasPrefix("final committed: ") }) {
            print("recorded \(line)")
        }
        let doubles = doubled(words(final))
        print(doubles.isEmpty ? "no doubled words" : "doubled words (check by ear): \(doubles.joined(separator: ", "))")
        exit(0)
    }
    var failures: [String] = []
    let extra = doubled(words(final)).filter { !doubled(words(script)).map { $0.lowercased() }.contains($0.lowercased()) }
    if !extra.isEmpty { failures.append("doubled words: \(extra.joined(separator: ", "))") }
    let caps = seamCapitals(final, script: script)
    if !caps.isEmpty { failures.append("capitalized mid-sentence: \(caps.joined(separator: ", "))") }
    let lost = missingRuns(final, script: script)
    if !lost.isEmpty { failures.append("words lost: \(lost.map { "\"\($0)\"" }.joined(separator: ", "))") }
    let tail = words(script).suffix(2).map { $0.lowercased() }
    if words(final).suffix(2).map({ $0.lowercased() }) != Array(tail) {
        failures.append("last words missing: expected the text to end with \"\(tail.joined(separator: " "))\"")
    }
    if failures.isEmpty { print("ok: no doubled words, no capitals at seams, no words lost, last words present") }
    failures.forEach { print("FAIL: \($0)") }
    exit(failures.isEmpty ? 0 : 1)
}

try await main()

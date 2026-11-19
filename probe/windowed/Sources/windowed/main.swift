// The windowing of Sources/Diva/Recognizer.swift (DivaCore.Windowing) fed from
// an audio file in real time, cut right after the last spoken sample as if
// ⇧F12 came at once. Prints each step, then checks the final text against
// the script that was spoken:
//   windowed <audio> <script.txt> [--quiet] [--no-pad]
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

    var windowing = Windowing()
    var justCut = false
    var segment: [Float] = []
    var fed = 0
    let start = Date()
    // audio arrives in real time: decode whatever has "been spoken" by now
    while fed < audio.count {
        let due = min(audio.count, Int(Date().timeIntervalSince(start) * 16_000))
        segment += audio[fed..<due]
        fed = due
        guard segment.count >= 5_333 else { try await Task.sleep(for: .milliseconds(40)); continue }
        let words = try await decode(segment)
        let windowsBefore = windowing.windows
        let contextBefore = windowing.contextSeconds
        let drop = windowing.update(words: words, segmentDuration: Double(segment.count) / 16_000)
        if ProcessInfo.processInfo.environment["SEAMS"] != nil {
            let fmt = { (ws: ArraySlice<Word>) in ws.map { String(format: "%@ %.2f-%.2f", $0.text, $0.start, $0.end) }.joined(separator: " | ") }
            if justCut { print("  after cut, context \(String(format: "%.2f", contextBefore)): \(fmt(words.prefix(8)))"); justCut = false }
            if windowing.windows > windowsBefore {
                print("CUT drop \(String(format: "%.2f", drop)) context now \(String(format: "%.2f", windowing.contextSeconds)); last confirmed \(fmt(windowing.confirmed.suffix(3))); decode \(fmt(words.suffix(from: max(0, words.count - 12))))")
                justCut = true
            }
        }
        segment.removeFirst(min(segment.count, Int(drop * 16_000)))
        if !quiet {
            let t = windowing.text
            print(String(format: "%5.2fs seg %.1fs | %@ |%@", Date().timeIntervalSince(start),
                         Double(segment.count) / 16_000, String(t.confirmed.suffix(60)), t.marked))
        }
    }
    // the stop: one last decode of the rest, as Recognizer.finish does
    let pads = args.contains("--no-pad") ? [0] : [16_000, 24_000]
    var decodes: [[Word]] = []
    for pad in pads { decodes.append(try await decode(segment + [Float](repeating: 0, count: pad))) }
    windowing.finish(decodes: decodes)
    let t = windowing.text
    let final = t.confirmed + t.marked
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

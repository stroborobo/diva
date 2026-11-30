// Recordings for the test phase: per dictation the audio as WAV and every
// recognizer result with its time, so a dictation can be replayed headless
// (make replay). Stays on this Mac; files older than 30 days are deleted
// (spec 0.4.8).
import Foundation

public enum Recording {
    /// `defaults write de.stroborobo.Diva keepRecordings -bool false` turns it off.
    public static let defaultsKey = "keepRecordings"

    public static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Diva/Recordings")
    }

    /// One recognizer result: seconds of audio heard, confirmed and marked text.
    public struct Result: Equatable, Sendable {
        public var audioSeconds: Double
        public var confirmed: String
        public var marked: String
        public init(audioSeconds: Double, confirmed: String, marked: String) {
            self.audioSeconds = audioSeconds; self.confirmed = confirmed; self.marked = marked
        }
    }

    /// "2026-11-19 101530", the file name without extension.
    public static func stem(_ date: Date) -> String { stemFormat.string(from: date) }

    // DateFormatter is expensive to make; formatting from it is thread safe.
    nonisolated(unsafe) static let stemFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HHmmss"
        return f
    }()

    public static let keepDays = 30

    /// The files (`.wav`, `.txt`) whose name's date is more than `keepDays` before
    /// `now`. The name decides, not the file's dates: copying or touching a file
    /// must not keep it. Other names are never listed.
    public static func expired(_ names: [String], now: Date) -> [String] {
        let limit = now.addingTimeInterval(-Double(keepDays) * 86_400)
        return names.filter { name in
            let url = URL(fileURLWithPath: name)
            guard ["wav", "txt"].contains(url.pathExtension),
                  let date = stemFormat.date(from: url.deletingPathExtension().lastPathComponent) else { return false }
            return date < limit
        }
    }

    /// 16-bit mono PCM WAV.
    public static func wav(_ samples: [Float], sampleRate: Int = Audio.sampleRate) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for s in samples { u16(UInt16(bitPattern: Int16((max(-1, min(1, s)) * 32767).rounded()))) }
        return d
    }

    /// The text file beside the WAV: a header, one line per result, and the
    /// text that ended up committed into the field.
    public static func transcript(start: Date, audioSeconds: Double, windows: Int, language: String?,
                                  results: [Result], committed: String) -> String {
        var lines = ["# Diva recording \(stem(start)), \(String(format: "%.1f", audioSeconds)) s audio, \(windows) windows, language \(language ?? "auto")"]
        lines += results.map { String(format: "%7.2f s", $0.audioSeconds) + " | confirmed: \($0.confirmed) | marked: \($0.marked)" }
        lines.append("final committed: \(committed)")
        return lines.joined(separator: "\n") + "\n"
    }
}

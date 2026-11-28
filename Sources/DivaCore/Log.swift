// A plain log both processes append to, so one file shows a hotkey press end
// to end: ~/Library/Logs/Diva.log. Never logs dictated text.
import Foundation

public enum DivaLog {
    public static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Diva.log")
    /// Above this size the app moves the log to Diva.log.old at start.
    static let maxBytes = 1_000_000

    /// One line per call; O_APPEND keeps lines from both processes whole.
    public static func write(_ who: String, _ message: String) {
        let line = "\(timestamp(Date())) \(who): \(message)\n"
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        _ = line.withCString { Darwin.write(fd, $0, strlen($0)) }
    }

    /// Called once at app start: keeps the log from growing without bound.
    public static func rotateIfLarge() {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > maxBytes else { return }
        let old = url.deletingPathExtension().appendingPathExtension("log.old")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: url, to: old)
    }

    /// The field check's polls in one word: "1" the target app's field is
    /// attached, "x" another app's, "0" none, "-" the input method did not
    /// answer. "000001" reads at a glance.
    public static func polls(_ replies: [String?], target: String?) -> String {
        String(replies.map { reply -> Character in
            switch reply {
            case nil: "-"
            case "": "0"
            case target: "1"
            default: "x"
            }
        })
    }

    public static func timestamp(_ date: Date) -> String { timestampFormat.string(from: date) }

    // DateFormatter is expensive to make; formatting from it is thread safe.
    private nonisolated(unsafe) static let timestampFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
}

/// Logs the first failure of a series and stays quiet until a success ends
/// it: a service that is down would otherwise write a line per call.
public struct FirstFailureOnly: Equatable, Sendable {
    private var down = false

    public init() {}

    /// Feed every result; true when this one is worth a log line.
    public mutating func shouldLog(failed: Bool) -> Bool {
        defer { down = failed }
        return failed && !down
    }
}

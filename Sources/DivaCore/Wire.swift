// The two local message ports between Diva.app and its input method. Text
// travels only over these (never over distributed notifications, which any
// process can read).
import Foundation

public enum Wire {
    public static let imePort = "de.stroborobo.diva.ime"
    public static let appPort = "de.stroborobo.diva.app"
    public static let imeBundleID = "de.stroborobo.inputmethod.Diva"
    public static let appBundleID = "de.stroborobo.Diva"

    /// App -> input method. Payload: UTF-8 text where there is any.
    public enum ToIME: Int32 {
        case begin = 1      // a dictation starts: keep keys out of the field
        case end = 2        // dictation over: forget the field
        case mark = 3       // replace the marked text
        case commit = 4     // replace the marked text with final text
        case hasField = 5   // reply the bundle id of the attached field's app, "" for none
        case ping = 6       // reply "pong"; also reports the bundle's version
        case markPlaceholder = 7  // like mark, but the text is never committed (placeholder, rejected words)
    }

    /// Input method -> app.
    public enum ToApp: Int32 {
        case focusLost = 1  // the field lost the focus (or the input source changed)
    }

    public static func data(_ s: String) -> Data { Data(s.utf8) }
}

/// The input method's guard against a dead app. While a dictation runs it
/// swallows every key, so it must not stay in that state when Diva is gone
/// (killed, crashed, replaced by `make install`). It looks for the app's port
/// at an interval and gives up after a few misses in a row; one miss may be
/// a restart in progress.
public struct AppWatch: Equatable, Sendable {
    /// Seconds between two looks at the app's port.
    public static let interval = 1.0
    /// Misses in a row after which the dictation ends.
    public static let missesToEnd = 2

    private var misses = 0

    public init() {}

    /// One look; true when the dictation has to end now.
    public mutating func observe(appAlive: Bool) -> Bool {
        misses = appAlive ? 0 : misses + 1
        return misses >= Self.missesToEnd
    }
}

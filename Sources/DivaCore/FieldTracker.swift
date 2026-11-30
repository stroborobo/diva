// Which client (text field) the input method may write to, and whether a
// lost focus is real. Pure: the input method feeds it IMK's calls with times.
//
// Some apps (World of Warcraft) activate their text input client only for a
// moment: an activate and a deactivate of the same client within a few
// milliseconds, on app activation and while text arrives; their client still
// takes text afterwards. Such a pair is not a focus change. A real one is a
// deactivate with no activate of that client close to it, or another client
// attaching with no activate of the dictation's client
// close to it: WoW does not deactivate its client when it goes to the
// background, so another app's field attaching is the only sign.
//
// A commit request alone is no focus change: WoW sends one when its chat
// opens, and the client keeps the field until it detaches. Diva's own
// fields (its settings window, in front for a moment while Diva hands the
// front back to the app) are not tracked at all.
public struct FieldTracker: Equatable, Sendable {
    /// An activate of the same client this close to a deactivate makes it a toggle.
    public static let toggleWindow = 0.15

    /// The client this dictation writes to: the one attached at begin, else
    /// the first one attached after it. Another field getting the focus later
    /// does not change it, so the text so far is committed where it was shown.
    public private(set) var target: Int?
    private var attachedNow: Int?
    private var begun = false
    private var apps: [Int: String] = [:]
    private var lastActivate: [Int: Double] = [:]

    public init() {}

    public mutating func activate(_ client: Int, app: String, at time: Double) {
        guard app != Wire.appBundleID else { return }
        attachedNow = client
        apps[client] = app
        lastActivate[client] = time
        if begun, target == nil { target = client }
    }

    public mutating func deactivate(_ client: Int) {
        if attachedNow == client { attachedNow = nil }
    }

    /// The app in front when the dictation began (nil when it was Diva or unknown).
    private var home: String?

    /// A dictation starts: only a client attached now or from here on counts.
    public mutating func begin(frontmost: String? = nil) {
        begun = true
        target = attachedNow
        home = frontmost == Wire.appBundleID ? nil : frontmost
    }

    /// A dictation ends. What belongs to it goes: the target and the entries of
    /// clients that detached. The attached client keeps its entry, because the
    /// next `begin` makes it the target and `fieldApp` reads its app.
    public mutating func end() {
        begun = false
        target = nil
        home = nil
        apps = apps.filter { $0.key == attachedNow }
        lastActivate = lastActivate.filter { $0.key == attachedNow }
    }

    public func isAttached(_ client: Int) -> Bool { attachedNow == client }

    /// The app of the field this dictation writes to, nil when none: the
    /// answer to has_text_field. A client attached before the dictation and
    /// detached since does not count.
    public var fieldApp: String? { target.flatMap { apps[$0] } }

    /// Asked `toggleWindow` after `client` lost the focus at `time`: whether
    /// the field this dictation writes to really lost it.
    public func isFocusLoss(_ client: Int, at time: Double) -> Bool {
        guard begun, client == target else { return false }
        if let activated = lastActivate[client], abs(activated - time) <= Self.toggleWindow { return false }
        return true
    }

    /// Asked `toggleWindow` after the frontmost application changed (or a
    /// client attached or detached): whether another app is in front of the
    /// one the dictation began in. Client events cannot tell this reliably: a
    /// client's bounce in the same few milliseconds as another app's attach
    /// hides the order (30 Nov 15:15:56, Claude app and Safari). The front
    /// app does not change with a client's toggle (World of Warcraft), and
    /// Diva itself in front (reactivation, its settings) is not a loss.
    public func isLeftBehind(frontmost: String?) -> Bool {
        guard begun, let home, let frontmost else { return false }
        return frontmost != home && frontmost != Wire.appBundleID
    }

    /// Asked `toggleWindow` after `other` attached: whether it took the focus
    /// from the field this dictation writes to. It did when it is the attached
    /// client now and attached after the dictation's client last did. A bounce
    /// of the dictation's own client right before (Claude's app activates and
    /// deactivates its client while another app comes to the front) must not
    /// hide that, so the target's activate is compared by order, not by distance.
    public func isTakenOver(by other: Int) -> Bool {
        guard begun, let target, other != target, apps[other] != nil, attachedNow == other,
              let attached = lastActivate[other] else { return false }
        return attached > (lastActivate[target] ?? -.infinity)
    }
}

/// A client that asks the input method to commit (Electron does when its
/// window loses the focus) expects the marked text to be inserted then; it
/// drops it when it is committed 200 ms later, after the focus decision
/// (30 Nov 14:42:25: asked, detached, Finder attached, committed). So the
/// committable marked text is inserted at the request. A client that only
/// bounces keeps the dictation going: what the app sends next (confirmed
/// text, marks, the final text) contains that text, which is then not
/// inserted again.
public struct EarlyCommit: Equatable, Sendable {
    /// What the field holds from an early insertion that the app has not
    /// committed itself yet. Committed text and shown marks are taken from it
    /// in order, so nothing is inserted twice and nothing is left out.
    private var pending = ""

    public init() {}

    /// The client asked to commit: the text to insert now (nil: nothing to insert).
    public mutating func request(marked: String) -> String? {
        let rest = shown(marked)
        guard !rest.isEmpty else { return nil }
        pending += rest
        return rest
    }

    /// `text` is what the app commits into the field. Returns what still has to
    /// be inserted. A commit that only covers the start of the early insertion
    /// inserts nothing and leaves the rest pending ("foo bar" inserted, then
    /// "foo" confirmed); one that goes beyond it inserts only the extra. When
    /// the text does not fit (the recognizer revised it), it is inserted whole
    /// and the earlier insertion stays.
    public mutating func remainder(of text: String) -> String {
        if text.hasPrefix(pending) {
            defer { pending = "" }
            return String(text.dropFirst(pending.count))
        }
        if pending.hasPrefix(text) {
            pending = String(pending.dropFirst(text.count).drop { $0.isWhitespace })
            return ""
        }
        pending = ""
        return text
    }

    /// The marked text to show while an early insertion stands.
    public func shown(_ text: String) -> String {
        if text.hasPrefix(pending) { return String(text.dropFirst(pending.count)) }
        return pending.hasPrefix(text) ? "" : text
    }

    public mutating func reset() { pending = "" }
}

/// Whether a field check that found no field tries once more with the app
/// reactivated. The input method does not always attach at once after a
/// restart, nor shortly after a dictation ended (30 Nov 15:17: presses 1.4 s
/// and 0.2 s after an end saw no field for the whole wait, the press after
/// each worked). The cause is not known; one reactivation is what helped at
/// the first press after a start.
public enum FieldRetry {
    /// A press this soon after an end counts as "shortly after".
    public static let afterEnd = 10.0

    public static func shouldRetry(found: Bool, firstSinceStart: Bool, secondsSinceLastEnd: Double?,
                                   profileReactivates: Bool) -> Bool {
        guard !found, !profileReactivates else { return false }
        return firstSinceStart || (secondsSinceLastEnd.map { $0 < afterEnd } ?? false)
    }
}

/// One space before a dictation's first text when the character before the
/// cursor is not whitespace and the field is not empty there (spec 0.4.7), so
/// two dictations do not run together ("plaisir.Donc"). A text that starts
/// with punctuation gets none. A field that does not tell what stands before
/// the cursor (Electron may not) counts as the last character Diva committed
/// into the same field.
public struct LeadingSpace: Equatable, Sendable {
    /// Decided at the first text of a dictation.
    private var wanted: Bool?
    /// The last character Diva committed, per field (the input method's client).
    private var lastCommitted: [Int: Character] = [:]

    public init() {}

    /// A dictation starts: decide again at its first text.
    public mutating func begin() { wanted = nil }

    /// What the field says stands before the cursor.
    public enum Before: Equatable, Sendable {
        case character(Character)
        /// The cursor is at the start (an empty field): nothing to run into, and
        /// the memory of Diva's last commit does not apply (the field was cleared).
        case startOfField
        /// The field does not say: Diva's own memory decides, which is empty for a new field.
        case unknown
    }

    public mutating func decide(field: Int, before: Before) {
        guard wanted == nil else { return }
        switch before {
        case let .character(c): wanted = !c.isWhitespace
        case .startOfField: wanted = false
        case .unknown: wanted = lastCommitted[field].map { !$0.isWhitespace } ?? false
        }
    }

    public var isDecided: Bool { wanted != nil }

    /// `text` with the space in front, when it is wanted and `text` starts with
    /// a letter, digit or the like. Texts that start with a space already stay.
    public func applied(to text: String) -> String {
        guard wanted == true, let first = text.first, !first.isWhitespace, !first.isPunctuation else { return text }
        return " " + text
    }

    /// Text went into the field for good: the dictation's first text is done
    /// (what comes after continues it) and the last character is remembered.
    public mutating func committed(_ text: String, field: Int) {
        guard let last = text.last else { return }
        lastCommitted[field] = last
        wanted = false
    }
}

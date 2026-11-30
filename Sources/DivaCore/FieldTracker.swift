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

    /// A dictation starts: only a client attached now or from here on counts.
    public mutating func begin() {
        begun = true
        target = attachedNow
    }

    /// A dictation ends. What belongs to it goes: the target and the entries of
    /// clients that detached. The attached client keeps its entry, because the
    /// next `begin` makes it the target and `fieldApp` reads its app.
    public mutating func end() {
        begun = false
        target = nil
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

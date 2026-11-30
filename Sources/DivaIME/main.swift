// Diva's input method: writes into the focused field what the app sends it,
// as marked text or as committed text. Holds no model and no microphone.
import Cocoa
import DivaCore
import InputMethodKit

let notFound = NSRange(location: NSNotFound, length: NSNotFound)

/// IMK creates one controller per client. Which one text goes to, and
/// whether a lost focus is real, is decided by DivaCore.FieldTracker.
final class Session {
    nonisolated(unsafe) static var tracker = FieldTracker()
    nonisolated(unsafe) static var controllers: [Int: DivaIMEController] = [:]
    nonisolated(unsafe) static var dictating = false
    /// A write was refused in this dictation; reported once.
    nonisolated(unsafe) static var refused = false
    /// The marked text as last shown, for an orphaned dictation to commit.
    nonisolated(unsafe) static var marked = ""
    /// Marked text inserted because the client asked to commit (see EarlyCommit).
    nonisolated(unsafe) static var early = EarlyCommit()
    /// The space before a dictation's first text (see LeadingSpace).
    nonisolated(unsafe) static var spacing = LeadingSpace()
    /// Kept so the tone is not freed while it plays.
    nonisolated(unsafe) static var tone: NSSound?
    /// Runs while a dictation does: ends it when the app is gone (see AppWatch).
    nonisolated(unsafe) static var watchdog: DispatchSourceTimer?
    static var target: DivaIMEController? { tracker.target.flatMap { controllers[$0] } }
}

func now() -> Double { ProcessInfo.processInfo.systemUptime }

func log(_ message: String) { DivaLog.write("ime", message) }

func clientID(_ sender: Any!) -> String {
    (sender as? IMKTextInput)?.bundleIdentifier() ?? "?"
}

/// How long a send to the app may block the input method.
let sendTimeout: CFTimeInterval = 0.5

func appPortExists() -> Bool {
    CFMessagePortCreateRemote(nil, Wire.appPort as CFString) != nil
}

func sendToApp(_ id: Wire.ToApp) {
    guard let port = CFMessagePortCreateRemote(nil, Wire.appPort as CFString) else {
        log("\(id) not sent: the app's port \(Wire.appPort) is gone")
        return
    }
    let status = CFMessagePortSendRequest(port, id.rawValue, nil, sendTimeout, 0, nil, nil)
    if status != kCFMessagePortSuccess { log("\(id) not sent: status \(status)") }
}

/// A dictation begins: keys stay out of the field until `endDictation`.
@MainActor func beginDictation() {
    Session.dictating = true
    Session.refused = false
    Session.marked = ""
    Session.early.reset()
    Session.spacing.begin()
    Session.tracker.begin(frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    var watch = AppWatch()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + AppWatch.interval, repeating: AppWatch.interval)
    timer.setEventHandler {
        guard watch.observe(appAlive: appPortExists()) else { return }
        MainActor.assumeIsolated {
            log("the app is gone: ending the dictation")
            // The marked text as it stands goes into the field ("…" is only a placeholder).
            // The app said which marked text may be committed; a placeholder or a rejected dictation's words may not.
            Session.target?.commit(Session.marked)
            Session.tone = NSSound(data: ToneSynth.wav(.aborted))
            Session.tone?.play()
            endDictation()
        }
    }
    Session.watchdog?.cancel()
    Session.watchdog = timer
    timer.resume()
}

/// The dictation is over, by the app or because the app is gone.
@MainActor func endDictation() {
    Session.watchdog?.cancel()
    Session.watchdog = nil
    Session.dictating = false
    Session.early.reset()
    Session.tracker.end()
    // Controllers of fields that are not attached any more are not needed.
    Session.controllers = Session.controllers.filter { Session.tracker.isAttached($0.key) }
}

@objc(DivaIMEController)
final class DivaIMEController: IMKInputController {
    private var id: Int { ObjectIdentifier(self).hashValue }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        Session.controllers[id] = self
        Session.tracker.activate(id, app: clientID(sender), at: now())
        log("attached to a field in \(clientID(sender))")
        otherFieldMayHaveFocus()
        Self.frontmostMayHaveChanged()
    }

    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(NSEvent.EventTypeMask.keyDown.rawValue)
    }

    /// While Diva owns the marked text, keys must not reach the field.
    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        Session.dictating
    }

    override func deactivateServer(_ sender: Any!) {
        super.deactivateServer(sender)
        Session.tracker.deactivate(id)
        // A late show or commit may still go to the dictation's field, so its
        // controller stays until the dictation ends.
        if Session.tracker.target != id { Session.controllers[id] = nil }
        log("detached from \(clientID(sender))")
        focusMayBeLost()
        Self.frontmostMayHaveChanged()
    }

    /// Not a focus loss in itself (FieldTracker): WoW asks when its chat
    /// opens. But a client that loses the focus (Electron) asks and drops the
    /// marked text it still holds when it is committed later, so the
    /// committable text goes in now.
    override func commitComposition(_ sender: Any!) {
        log("asked to commit by \(clientID(sender))")
        guard Session.dictating, Session.tracker.target == id,
              let text = Session.early.request(marked: Session.marked) else { return }
        log("inserted \(text.count) characters at the request")
        (sender as? IMKTextInput)?.insertText(text, replacementRange: notFound)
    }

    /// Decided a moment later: an activate of this client right before or
    /// after makes it a toggle (World of Warcraft does that), not a focus change.
    private func focusMayBeLost() {
        guard Session.dictating else { return }
        let id = self.id, time = now()
        DispatchQueue.main.asyncAfter(deadline: .now() + FieldTracker.toggleWindow + 0.01) {
            guard Session.dictating, Session.tracker.target == id else { return }
            if Session.tracker.isFocusLoss(id, at: time) {
                log("field lost during dictation")
                sendToApp(.focusLost)
            } else {
                log("activate and deactivate of the same field: not a focus change")
            }
        }
    }

    /// The app in front is not the one the dictation began in (FieldTracker):
    /// asked a moment after every client event and every change of the front
    /// app. The decision is made after `toggleWindow`, so a quick switch away
    /// and back ends nothing.
    static func frontmostMayHaveChanged() {
        guard Session.dictating else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + FieldTracker.toggleWindow + 0.01) {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard Session.dictating, Session.tracker.isLeftBehind(frontmost: front) else { return }
            log("\(front ?? "?") is in front of the dictation's app: focus lost")
            sendToApp(.focusLost)
        }
    }

    /// Another client attached while this dictation writes to a field: it
    /// took the focus unless the dictation's client attaches again at once.
    private func otherFieldMayHaveFocus() {
        guard Session.dictating, let target = Session.tracker.target, target != id else { return }
        let id = self.id, app = Session.tracker.fieldApp ?? "?"
        DispatchQueue.main.asyncAfter(deadline: .now() + FieldTracker.toggleWindow + 0.01) {
            guard Session.dictating, Session.tracker.isTakenOver(by: id) else { return }
            log("another field took the focus from \(app) during dictation")
            sendToApp(.focusLost)
        }
    }

    /// Text goes only into the dictation's field: when this controller's
    /// client now reports another app, nothing is written and the dictation
    /// ends as a focus loss.
    private func clientIsTheField() -> Bool {
        let app = (client() as IMKTextInput?)?.bundleIdentifier()
        guard app == Session.tracker.fieldApp else {
            guard !Session.refused else { return false }
            Session.refused = true
            log("refused to write: the client reports \(app ?? "none"), the dictation's field is in \(Session.tracker.fieldApp ?? "none")")
            sendToApp(.focusLost)
            return false
        }
        return true
    }

    /// What stands before the marked text, or before the cursor when nothing is
    /// marked: a character, the start of the field (position 0), or nothing
    /// reported (no position, or no text for it).
    private func characterBeforeCursor() -> LeadingSpace.Before {
        guard let input = client() as IMKTextInput? else { return .unknown }
        let marked = input.markedRange()
        let start = marked.location != NSNotFound ? marked.location : input.selectedRange().location
        guard start != NSNotFound else { return .unknown }
        guard start > 0 else { return .startOfField }
        guard let c = input.attributedSubstring(from: NSRange(location: start - 1, length: 1))?.string.first else { return .unknown }
        return .character(c)
    }

    /// The dictation's first committable text gets the space in front that
    /// keeps it from running into the text before it; decided once per dictation.
    private func spaced(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        if !Session.spacing.isDecided {
            let before = characterBeforeCursor()
            Session.spacing.decide(field: id, before: before)
            switch before {
            case let .character(c): log("before the cursor: \"\(c)\"")
            case .startOfField: log("before the cursor: start of the field (position 0 reported), no space")
            case .unknown: log("before the cursor: nothing reported, using the last text Diva committed there")
            }
        }
        return Session.spacing.applied(to: text)
    }

    func show(_ text: String, committable: Bool = true) {
        guard clientIsTheField() else { return }
        let text = committable ? spaced(text) : text
        Session.marked = committable ? text : ""
        let shown = Session.early.shown(text)
        // Like Apple's dictation: underlined, the cursor at the end, never selected.
        let styled = NSAttributedString(string: shown, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .markedClauseSegment: 0,
        ])
        client()?.setMarkedText(styled, selectionRange: NSRange(location: shown.utf16.count, length: 0),
                                replacementRange: notFound)
    }

    func commit(_ text: String) {
        guard clientIsTheField() else { return }
        let text = spaced(text)
        log("commit, \(text.count) characters")
        Session.spacing.committed(text, field: id)
        Session.marked = ""
        let rest = Session.early.remainder(of: text)
        if rest.isEmpty { show("") } else { client()?.insertText(rest, replacementRange: notFound) }
    }
}

let handleRequest: CFMessagePortCallBack = { _, msgid, data, _ in
    let text = data.flatMap { String(data: $0 as Data, encoding: .utf8) } ?? ""
    var reply = ""
    MainActor.assumeIsolated {
        switch Wire.ToIME(rawValue: msgid) {
        case .begin:
            beginDictation()
            log("begin; field already attached: \(Session.tracker.fieldApp ?? "none")")
        case .end:
            endDictation()
            log("end")
        case .mark: Session.target?.show(text)
        case .markPlaceholder: Session.target?.show(text, committable: false)
        case .commit: Session.target?.commit(text)
        case .hasField: reply = Session.tracker.fieldApp ?? ""
        case .ping: reply = "pong"
        case nil: break
        }
    }
    return Unmanaged.passRetained(Wire.data(reply) as CFData)
}

func main() {
    let info = Bundle.main.infoDictionary!
    log("started, pid \(getpid()), version \(info["CFBundleVersion"] as? String ?? "?")")
    let server = IMKServer(name: info["InputMethodConnectionName"] as? String,
                           bundleIdentifier: Bundle.main.bundleIdentifier)
    guard let port = CFMessagePortCreateLocal(nil, Wire.imePort as CFString, handleRequest, nil, nil) else {
        log("port \(Wire.imePort) is taken; exiting")
        exit(1)
    }
    CFMessagePortSetDispatchQueue(port, .main)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
        DivaIMEController.frontmostMayHaveChanged()
    }
    log("port up, IMK server \(server == nil ? "missing" : "up")")
    // Both must live as long as the process: a released port or server stops answering.
    withExtendedLifetime((server, port)) { NSApplication.shared.run() }
}
main()

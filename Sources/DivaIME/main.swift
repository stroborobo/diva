// Diva's input method: writes into the focused field what the app sends it,
// as marked text or as committed text. Holds no model and no microphone.
import Cocoa
import DivaCore
import InputMethodKit

let notFound = NSRange(location: NSNotFound, length: NSNotFound)

/// IMK creates one controller per client; the IME writes through the one that
/// was activated last. The marked text of a field that lost the focus is
/// committed into that field's client, not into the field focused now.
final class Session {
    nonisolated(unsafe) static var controller: DivaIMEController?
    nonisolated(unsafe) static var dictating = false
}

func log(_ message: String) { DivaLog.write("ime", message) }

func clientID(_ sender: Any!) -> String {
    (sender as? IMKTextInput)?.bundleIdentifier() ?? "?"
}

func sendToApp(_ id: Wire.ToApp) {
    guard let port = CFMessagePortCreateRemote(nil, Wire.appPort as CFString) else { return }
    CFMessagePortSendRequest(port, id.rawValue, nil, 0.5, 0, nil, nil)
}

@objc(DivaIMEController)
final class DivaIMEController: IMKInputController {
    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        Session.controller = self
        log("attached to a field in \(clientID(sender))")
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
        log("detached from \(clientID(sender))")
        focusLost()
    }

    /// The client commits when it loses the field; the app decides what is
    /// committed, so only report it.
    override func commitComposition(_ sender: Any!) { focusLost() }

    private func focusLost() {
        guard Session.dictating, Session.controller === self else { return }
        log("field lost during dictation")
        sendToApp(.focusLost)
    }

    func show(_ text: String) {
        client()?.setMarkedText(text, selectionRange: NSRange(location: text.utf16.count, length: 0),
                                replacementRange: notFound)
    }

    func commit(_ text: String) {
        if text.isEmpty { show("") } else { client()?.insertText(text, replacementRange: notFound) }
    }
}

let handleRequest: CFMessagePortCallBack = { _, msgid, data, _ in
    let text = data.flatMap { String(data: $0 as Data, encoding: .utf8) } ?? ""
    var reply = ""
    MainActor.assumeIsolated {
        switch Wire.ToIME(rawValue: msgid) {
        case .begin:
            Session.dictating = true
            log("begin; field already attached: \(Session.controller != nil)")
        case .end: Session.dictating = false; Session.controller = nil; log("end")
        case .mark: Session.controller?.show(text)
        case .commit: Session.controller?.commit(text)
        case .hasField: reply = Session.controller == nil ? "0" : "1"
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
    log("port up, IMK server \(server == nil ? "missing" : "up")")
    // Both must live as long as the process: a released port or server stops answering.
    withExtendedLifetime((server, port)) { NSApplication.shared.run() }
}
main()

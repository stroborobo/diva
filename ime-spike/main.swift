// Spike: can an input method replace its marked text on its own timer,
// without a key press per update? That is what live dictation needs.
// Press "d" in a text field while Diva Spike is the input source: the
// marked text grows and corrects itself every 0.5 s, then is committed.
import Cocoa
import InputMethodKit

/// Marked-text versions shown one after another; the third corrects
/// "their" to "there" to show a mid-sentence replacement.
let script = [
    "Hello",
    "Hello their",
    "Hello there",
    "Hello there, this",
    "Hello there, this is Diva",
    "Hello there, this is Diva speaking",
    "Hello there, this is Diva speaking live in chat",
]

let notFound = NSRange(location: NSNotFound, length: NSNotFound)

@objc(DivaSpikeController)
final class DivaSpikeController: IMKInputController {
    private var timer: Timer?
    private var step = 0

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard timer == nil, event.type == .keyDown, event.characters == "d" else {
            return false
        }
        step = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        tick()
        return true
    }

    /// Uses `client()` instead of the sender captured at the key press, so
    /// the update reaches whatever field has focus now.
    private func tick() {
        guard let client = client() else { return stop() }
        if step < script.count {
            let text = script[step]
            client.setMarkedText(text,
                                 selectionRange: NSRange(location: text.utf16.count, length: 0),
                                 replacementRange: notFound)
            step += 1
        } else {
            client.insertText(script[script.count - 1], replacementRange: notFound)
            stop()
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Focus left the field mid-dictation: commit what is shown so far.
    override func commitComposition(_ sender: Any!) {
        guard timer != nil, step > 0, let client = sender as? IMKTextInput else { return }
        client.insertText(script[step - 1], replacementRange: notFound)
        stop()
    }
}

let info = Bundle.main.infoDictionary!
let server = IMKServer(name: info["InputMethodConnectionName"] as? String,
                       bundleIdentifier: Bundle.main.bundleIdentifier)
_ = server
NSApplication.shared.run()

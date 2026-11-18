// Does a Carbon global hotkey (shift+F12) fire for synthetic CGEvents posted at
// each tap location? Needs no permission to register; posting may need Accessibility.
import Carbon
import Cocoa

var hits = 0
func main() {
    var ref: EventHotKeyRef?
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in hits += 1; return noErr }, 1, &spec, nil, nil)
    let st = RegisterEventHotKey(UInt32(kVK_F12), UInt32(shiftKey), EventHotKeyID(signature: 0x44495641, id: 1), GetApplicationEventTarget(), 0, &ref)
    print("register status", st, "trusted(AX)", AXIsProcessTrusted())
    for (name, loc) in [("hid", CGEventTapLocation.cghidEventTap), ("session", .cgSessionEventTap), ("annotated", .cgAnnotatedSessionEventTap)] {
        let before = hits
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: CGKeyCode(kVK_F12), keyDown: down)!
            e.flags = .maskShift
            e.post(tap: loc)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        print(name, "fired:", hits - before)
    }
}
main()

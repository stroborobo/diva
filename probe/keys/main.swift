// Builds the synthetic key events Diva would post for each profile key and
// reads them back as NSEvent, without posting anything: key code,
// characters and flags as an app would see them.
import AppKit
import Carbon.HIToolbox

func describe(_ name: String, _ code: Int) {
    let source = CGEventSource(stateID: .hidSystemState)
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: true) else {
        print("\(name): no event"); return
    }
    let defaultFlags = event.flags.rawValue
    for (label, flags) in [("flags []", CGEventFlags()), ("flags fn", CGEventFlags.maskSecondaryFn)] {
        event.flags = flags
        guard let ns = NSEvent(cgEvent: event) else { print("\(name) \(label): no NSEvent"); continue }
        let chars = (ns.characters ?? "").unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
        print("\(name) code 0x\(String(code, radix: 16)) default flags 0x\(String(defaultFlags, radix: 16)) \(label): keyCode \(ns.keyCode) chars \(chars) modifierFlags 0x\(String(ns.modifierFlags.rawValue, radix: 16))")
    }
}

func main() {
    let keys: [(String, Int)] = [("Return", kVK_Return), ("Escape", kVK_Escape),
        ("F13", kVK_F13), ("F14", kVK_F14), ("F15", kVK_F15), ("F16", kVK_F16),
        ("F17", kVK_F17), ("F18", kVK_F18), ("F19", kVK_F19), ("F20", kVK_F20), ("F12", kVK_F12)]
    for (name, code) in keys { describe(name, code) }
}

main()

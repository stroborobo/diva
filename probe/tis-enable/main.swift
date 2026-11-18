// Lists input sources of the spike and tries to enable/select it from code.
import Carbon
import Foundation
func main() {
    let list = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    func prop(_ s: TISInputSource, _ k: CFString) -> Any? {
        guard let p = TISGetInputSourceProperty(s, k) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
    }
    for s in list {
        let id = prop(s, kTISPropertyInputSourceID) as? String ?? "?"
        if id.contains("Diva") || id.contains("ABC") || id.contains("German") {
            print(id, "enabled:", prop(s, kTISPropertyInputSourceIsEnabled) ?? "?", "selectable:", prop(s, kTISPropertyInputSourceIsSelectCapable) ?? "?")
            if id.contains("Diva") {
                print(" enable:", TISEnableInputSource(s), " select:", TISSelectInputSource(s))
            }
        }
    }
}
main()

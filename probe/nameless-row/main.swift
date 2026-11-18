// Lists every TIS source whose id or bundle id mentions "stroborobo", with
// all properties System Settings could use for the row. Read only.
import Carbon
import Foundation

func prop(_ s: TISInputSource, _ k: CFString) -> Any? {
    guard let p = TISGetInputSourceProperty(s, k) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()
}

func main() {
    let all = (TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
    let keys: [(String, CFString)] = [
        ("id", kTISPropertyInputSourceID), ("bundle", kTISPropertyBundleID),
        ("mode", kTISPropertyInputModeID), ("type", kTISPropertyInputSourceType),
        ("category", kTISPropertyInputSourceCategory), ("name", kTISPropertyLocalizedName),
        ("langs", kTISPropertyInputSourceLanguages), ("enabled", kTISPropertyInputSourceIsEnabled),
        ("enableCapable", kTISPropertyInputSourceIsEnableCapable),
        ("selectCapable", kTISPropertyInputSourceIsSelectCapable),
        ("iconURL", kTISPropertyIconImageURL),
    ]
    print("sources total: \(all.count)")
    for s in all {
        let id = prop(s, kTISPropertyInputSourceID) as? String ?? ""
        let b = prop(s, kTISPropertyBundleID) as? String ?? ""
        guard (id + b).lowercased().contains("stroborobo") else { continue }
        print("---")
        for (n, k) in keys { print("\(n): \(prop(s, k).map { "\($0)" } ?? "nil")") }
    }
}
main()

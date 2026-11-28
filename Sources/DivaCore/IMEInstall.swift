// The decisions behind Diva's input method install (the file work is in
// Sources/Diva/System.swift): when to copy it into ~/Library/Input Methods,
// when to register it, and when System Settings' source list cache is stale.
// Every touch risks the user's setup: replacing the files while the input
// method is enabled, or registering it again, must not undo that it was added
// in System Settings. So: nothing unless needed, and registration only when
// macOS does not know the source yet.
import Foundation

/// CFBundleVersion as macOS reads it: dot-separated integers, compared by component.
public struct BundleVersion: Comparable, Equatable, Sendable {
    let parts: [Int]

    public init(_ text: String?) {
        let parsed = (text ?? "").split(separator: ".").map { Int($0) ?? 0 }
        // Early builds used a 14-digit timestamp (20261118225113); that format is older than any real one.
        let components = (parsed.first ?? 0) > 100_000_000 ? [0] : parsed
        // Trailing zeros carry no value ("3" is "3.0"): dropping them lets the
        // synthesized == agree with <.
        parts = Array(components.reversed().drop { $0 == 0 }.reversed())
    }

    public static func < (a: BundleVersion, b: BundleVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}

public struct IMEInstallPlan: Equatable, Sendable {
    /// Replace the installed files with the bundled ones.
    public var copy: Bool
    /// Call TISRegisterInputSource.
    public var register: Bool
}

public func imeInstallPlan(installedVersion: String?, bundledVersion: String,
                           knownToSystem: Bool) -> IMEInstallPlan {
    let copy = installedVersion == nil || BundleVersion(installedVersion) < BundleVersion(bundledVersion)
    return IMEInstallPlan(copy: copy, register: installedVersion == nil || !knownToSystem)
}

/// System Settings' keyboard pane is sandboxed and keeps its own copy of the
/// input source list (`com.apple.IntlDataCache.le.kbdx` in its cache folder).
/// macOS does not rebuild that copy when an input method is installed or
/// removed while the pane is closed; a stale copy shows a removed input method
/// as a row without name or icon and leaves Diva out (probe/nameless-row).
/// The copy is stale when it does not list the installed bundle's path.
/// A missing copy is not stale: the pane builds a fresh one when it opens.
public func settingsCacheIsStale(_ cache: Data?, imeBundlePath: String) -> Bool {
    guard let cache else { return false }
    // The cache format is undocumented; paths are stored as plain UTF-8.
    return cache.range(of: Data(imeBundlePath.utf8)) == nil
}

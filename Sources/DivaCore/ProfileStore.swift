// profiles.json: strict on read (a fixed list of keys; anything else is an
// error that names where), atomic on write.
import Foundation

public struct ProfileFileError: Error, Equatable, CustomStringConvertible {
    public let description: String
}

public enum ProfileFile {
    private static let top: Set<String> = ["profiles"]
    private static let entry: Set<String> =
        ["bundle_id", "name", "key_before_start", "key_after_commit", "language", "reactivate_after_switch",
         "return_before_start", "return_after_commit"]

    private static func isBool(_ value: Any?) -> Bool {
        guard let n = value as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    /// A profile key, in today's form (`key`, a ProfileKey name) or the
    /// earlier Boolean one (`legacy`: true is Return). Missing reads as none.
    private static func key(_ item: [String: Any], _ key: String, legacy: String, at i: Int) throws -> ProfileKey {
        let allowed = ProfileKey.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
        switch (item[key], item[legacy]) {
        case (nil, nil): return .none
        case let (s as String, nil):
            guard let k = ProfileKey(rawValue: s) else {
                throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `\(key)` must be \(allowed)")
            }
            return k
        case let (nil, b as NSNumber) where isBool(b): return b.boolValue ? .return : .none
        case (nil, _):
            throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `\(legacy)` must be true or false")
        case (_, nil):
            throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `\(key)` must be \(allowed)")
        default:
            throw ProfileFileError(
                description: "profiles.json: profiles[\(i)]: both `\(key)` and its earlier form `\(legacy)`; keep only `\(key)`")
        }
    }

    private static func nearest(_ key: String, in known: Set<String>) -> String {
        guard let guess = known.min(by: { distance($0, key) < distance($1, key) }),
              distance(guess, key) <= 3 else { return "" }
        return " (did you mean `\(guess)`?)"
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var prev = row[0]; row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return row[b.count]
    }

    public static func decode(_ data: Data) throws -> [Profile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProfileFileError(description: "profiles.json: not a JSON object")
        }
        for key in root.keys where !top.contains(key) {
            throw ProfileFileError(description: "profiles.json: unknown key `\(key)`\(nearest(key, in: top))")
        }
        guard let list = root["profiles"] as? [[String: Any]] else {
            throw ProfileFileError(description: "profiles.json: `profiles` must be a list of objects")
        }
        var seen = Set<String>()
        return try list.enumerated().map { i, item in
            for key in item.keys where !entry.contains(key) {
                throw ProfileFileError(
                    description: "profiles.json: profiles[\(i)]: unknown key `\(key)`\(nearest(key, in: entry))")
            }
            guard let id = item["bundle_id"] as? String, let name = item["name"] as? String else {
                throw ProfileFileError(description: "profiles.json: profiles[\(i)]: missing or mistyped field")
            }
            let before = try key(item, "key_before_start", legacy: "return_before_start", at: i)
            let after = try key(item, "key_after_commit", legacy: "return_after_commit", at: i)
            let language: String?
            switch item["language"] {
            case nil, is NSNull: language = nil
            case let s as String: language = s
            default: throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `language` must be text or null")
            }
            // Optional: profiles written before it existed stay valid. The
            // earlier Boolean form reads as always (true) or never (false).
            let reactivate: Reactivation
            switch item["reactivate_after_switch"] {
            case nil: reactivate = .never
            case let s as String:
                guard let r = Reactivation(rawValue: s) else {
                    throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `reactivate_after_switch` must be \(Reactivation.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", "))")
                }
                reactivate = r
            case let b as NSNumber where CFGetTypeID(b) == CFBooleanGetTypeID(): reactivate = b.boolValue ? .always : .never
            default:
                throw ProfileFileError(description: "profiles.json: profiles[\(i)]: `reactivate_after_switch` must be \(Reactivation.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", "))")
            }
            guard seen.insert(id).inserted else {
                throw ProfileFileError(description: "profiles.json: profiles[\(i)]: duplicate bundle_id `\(id)`")
            }
            return Profile(bundleID: id, name: name, keyBeforeStart: before,
                           keyAfterCommit: after, language: language, reactivateAfterSwitch: reactivate)
        }
    }

    public static func encode(_ profiles: [Profile]) throws -> Data {
        let items: [[String: Any]] = profiles.map {
            ["bundle_id": $0.bundleID, "name": $0.name, "key_before_start": $0.keyBeforeStart.rawValue,
             "key_after_commit": $0.keyAfterCommit.rawValue, "language": $0.language as Any? ?? NSNull(),
             "reactivate_after_switch": $0.reactivateAfterSwitch.rawValue]
        }
        return try JSONSerialization.data(withJSONObject: ["profiles": items],
                                          options: [.prettyPrinted, .sortedKeys])
    }

    /// A missing file means no profiles; an invalid one throws and stays untouched.
    public static func load(from url: URL) throws -> [Profile] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try decode(Data(contentsOf: url))
    }

    public static func save(_ profiles: [Profile], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(profiles).write(to: url, options: .atomic)
    }
}

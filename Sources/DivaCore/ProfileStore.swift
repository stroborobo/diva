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

    /// Every error of this file, so each message is built in one place.
    private static func fail(_ message: String, at i: Int? = nil) -> ProfileFileError {
        ProfileFileError(description: "profiles.json: " + (i.map { "profiles[\($0)]: " } ?? "") + message)
    }

    private static func quoted<T: RawRepresentable & CaseIterable>(_: T.Type) -> String where T.RawValue == String {
        T.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
    }

    /// A profile key, in today's form (`key`, a ProfileKey name) or the
    /// earlier Boolean one (`legacy`: true is Return). Missing reads as none.
    private static func key(_ item: [String: Any], _ key: String, legacy: String, at i: Int) throws -> ProfileKey {
        let mustBe = fail("`\(key)` must be \(quoted(ProfileKey.self))", at: i)
        switch (item[key], item[legacy]) {
        case (nil, nil): return .none
        case let (s as String, nil):
            guard let k = ProfileKey(rawValue: s) else { throw mustBe }
            return k
        case let (nil, b?) where isBool(b): return (b as? Bool) == true ? .return : .none
        case (nil, _): throw fail("`\(legacy)` must be true or false", at: i)
        case (_, nil): throw mustBe
        default: throw fail("both `\(key)` and its earlier form `\(legacy)`; keep only `\(key)`", at: i)
        }
    }

    /// The known key closest to `key`, as a hint; the same one every time:
    /// a tie goes to the key that sorts first.
    private static func nearest(_ key: String, in known: Set<String>) -> String {
        let ranked = known.sorted().map { (name: $0, distance: distance($0, key)) }
        guard let guess = ranked.min(by: { $0.distance < $1.distance }), guess.distance <= 3 else { return "" }
        return " (did you mean `\(guess.name)`?)"
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in 1...b.count {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return row[b.count]
    }

    public static func decode(_ data: Data) throws -> [Profile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw fail("not a JSON object")
        }
        for key in root.keys.sorted() where !top.contains(key) {
            throw fail("unknown key `\(key)`\(nearest(key, in: top))")
        }
        guard let list = root["profiles"] as? [[String: Any]] else {
            throw fail("`profiles` must be a list of objects")
        }
        var seen = Set<String>()
        return try list.enumerated().map { i, item in
            for key in item.keys.sorted() where !entry.contains(key) {
                throw fail("unknown key `\(key)`\(nearest(key, in: entry))", at: i)
            }
            guard let id = item["bundle_id"] as? String, let name = item["name"] as? String else {
                throw fail("missing or mistyped field", at: i)
            }
            let before = try key(item, "key_before_start", legacy: "return_before_start", at: i)
            let after = try key(item, "key_after_commit", legacy: "return_after_commit", at: i)
            let language: String?
            switch item["language"] {
            case nil, is NSNull: language = nil
            case let s as String: language = s
            default: throw fail("`language` must be text or null", at: i)
            }
            // Optional: profiles written before it existed stay valid. The
            // earlier Boolean form reads as always (true) or never (false).
            let reactivate: Reactivation
            switch item["reactivate_after_switch"] {
            case nil: reactivate = .never
            case let s as String:
                guard let r = Reactivation(rawValue: s) else {
                    throw fail("`reactivate_after_switch` must be \(quoted(Reactivation.self))", at: i)
                }
                reactivate = r
            case let b? where isBool(b): reactivate = (b as? Bool) == true ? .always : .never
            default: throw fail("`reactivate_after_switch` must be \(quoted(Reactivation.self))", at: i)
            }
            guard seen.insert(id).inserted else { throw fail("duplicate bundle_id `\(id)`", at: i) }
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

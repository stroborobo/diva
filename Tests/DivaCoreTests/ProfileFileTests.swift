import XCTest
@testable import DivaCore

final class ProfileFileTests: XCTestCase {
    func testRoundTrip() throws {
        let p = [Profile(bundleID: "a", name: "A", keyBeforeStart: .return, keyAfterCommit: .none, language: "de"),
                 Profile(bundleID: "b", name: "B")]
            + ProfileKey.allCases.map { Profile(bundleID: $0.rawValue, name: "K", keyBeforeStart: $0, keyAfterCommit: $0) }
        XCTAssertEqual(try ProfileFile.decode(ProfileFile.encode(p)), p)
    }
    func testKeysAreWrittenByName() throws {
        let p = [Profile(bundleID: "a", name: "A", keyBeforeStart: .f13, keyAfterCommit: .escape)]
        let item = try XCTUnwrap((try JSONSerialization.jsonObject(with: ProfileFile.encode(p)) as? [String: [[String: Any]]])?["profiles"]?.first)
        XCTAssertEqual(item["key_before_start"] as? String, "f13")
        XCTAssertEqual(item["key_after_commit"] as? String, "escape")
        XCTAssertNil(item["return_before_start"])
        XCTAssertNil(item["return_after_commit"])
    }
    func testTheEarlierReturnBooleansAreMigrated() throws {
        // The shape of a Wow profile written before keys existed.
        let wow = #"{"profiles":[{"bundle_id":"w","name":"Wow","return_before_start":true,"return_after_commit":true,"language":null,"reactivate_after_switch":"when_no_field"}]}"#
        let w = try XCTUnwrap(ProfileFile.decode(Data(wow.utf8)).first)
        XCTAssertEqual([w.keyBeforeStart, w.keyAfterCommit], [.return, .return])
        XCTAssertEqual(w.reactivateAfterSwitch, .whenNoField)
        let off = #"{"profiles":[{"bundle_id":"a","name":"A","return_before_start":false,"return_after_commit":true,"language":null}]}"#
        let a = try XCTUnwrap(ProfileFile.decode(Data(off.utf8)).first)
        XCTAssertEqual([a.keyBeforeStart, a.keyAfterCommit], [.none, .return])
        let neither = #"{"profiles":[{"bundle_id":"a","name":"A"}]}"#
        let n = try XCTUnwrap(ProfileFile.decode(Data(neither.utf8)).first)
        XCTAssertEqual([n.keyBeforeStart, n.keyAfterCommit], [.none, .none])
    }
    func testInvalidKeysAreErrors() {
        let entry = { (fields: String) in Data(#"{"profiles":[{"bundle_id":"a","name":"A",\#(fields)}]}"#.utf8) }
        XCTAssertThrowsError(try ProfileFile.decode(entry(#""key_before_start":"f21""#))) {
            XCTAssertTrue("\($0)".contains("`key_before_start` must be"))
        }
        XCTAssertThrowsError(try ProfileFile.decode(entry(#""key_after_commit":true"#)))
        XCTAssertThrowsError(try ProfileFile.decode(entry(#""return_after_commit":"return""#)))
        XCTAssertThrowsError(try ProfileFile.decode(entry(#""key_before_start":"none","return_before_start":false"#))) {
            XCTAssertTrue("\($0)".contains("keep only `key_before_start`"))
        }
    }
    func testReactivateAfterSwitchIsOptionalAndRoundTrips() throws {
        let old = #"{"profiles":[{"bundle_id":"a","name":"A","return_before_start":false,"return_after_commit":false,"language":null}]}"#
        XCTAssertEqual(try ProfileFile.decode(Data(old.utf8)).first?.reactivateAfterSwitch, .never)
        let p = Reactivation.allCases.map { Profile(bundleID: $0.rawValue, name: "W", reactivateAfterSwitch: $0) }
        XCTAssertEqual(try ProfileFile.decode(ProfileFile.encode(p)), p)
    }
    func testTheEarlierBooleanReactivationIsMigrated() throws {
        let json = { (v: String) in #"{"profiles":[{"bundle_id":"w","name":"W","return_before_start":false,"return_after_commit":false,"language":null,"reactivate_after_switch":\#(v)}]}"# }
        XCTAssertEqual(try ProfileFile.decode(Data(json("true").utf8)).first?.reactivateAfterSwitch, .always)
        XCTAssertEqual(try ProfileFile.decode(Data(json("false").utf8)).first?.reactivateAfterSwitch, .never)
        XCTAssertThrowsError(try ProfileFile.decode(Data(json("1").utf8)))
        XCTAssertThrowsError(try ProfileFile.decode(Data(json(#""sometimes""#).utf8)))
    }
    func testUnknownKeyIsErrorWithSuggestion() {
        let json = #"{"profiles":[{"bundle_id":"a","name":"A","return_before_start":true,"return_after_commit":true,"langauge":null}]}"#
        XCTAssertThrowsError(try ProfileFile.decode(Data(json.utf8))) {
            XCTAssertTrue("\($0)".contains("profiles[0]: unknown key `langauge`"))
            XCTAssertTrue("\($0)".contains("did you mean `language`"))
        }
    }
    func testUnknownTopKeyAndMissingField() {
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[],"x":1}"#.utf8)))
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[{"bundle_id":"a"}]}"#.utf8)))
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[{"name":"A"}]}"#.utf8)))
    }
    func testDuplicateBundleID() {
        let one = #"{"bundle_id":"a","name":"A","return_before_start":false,"return_after_commit":false}"#
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[\#(one),\#(one)]}"#.utf8)))
    }
    private func temporaryFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("diva-test-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("nested/profiles.json")
    }
    func testSaveThenLoadAgainstATemporaryFile() throws {
        let url = try temporaryFile()
        let p = [Profile(bundleID: "a", name: "A", keyBeforeStart: .f14, keyAfterCommit: .return, language: "en",
                         reactivateAfterSwitch: .whenNoField), Profile(bundleID: "b", name: "B")]
        try ProfileFile.save(p, to: url) // creates the missing folders
        XCTAssertEqual(try ProfileFile.load(from: url), p)
        try ProfileFile.save([], to: url) // replaces the file
        XCTAssertEqual(try ProfileFile.load(from: url), [])
    }
    func testAnInvalidFileThrowsOnLoadAndStaysUntouched() throws {
        let url = try temporaryFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let broken = Data(#"{"profiles":[{"bundle_id":"a"}]}"#.utf8)
        try broken.write(to: url)
        XCTAssertThrowsError(try ProfileFile.load(from: url))
        XCTAssertEqual(try Data(contentsOf: url), broken)
    }
    func testTheSuggestionForAnUnknownTopKey() {
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profile":[]}"#.utf8))) {
            XCTAssertEqual("\($0)", "profiles.json: unknown key `profile` (did you mean `profiles`?)")
        }
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[],"zzzzzzzzzz":1}"#.utf8))) {
            XCTAssertEqual("\($0)", "profiles.json: unknown key `zzzzzzzzzz`")
        }
    }
    func testMissingFileMeansNoProfiles() throws {
        XCTAssertEqual(try ProfileFile.load(from: URL(fileURLWithPath: "/nonexistent/x.json")), [])
    }
}

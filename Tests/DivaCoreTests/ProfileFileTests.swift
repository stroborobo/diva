import XCTest
@testable import DivaCore

final class ProfileFileTests: XCTestCase {
    func testRoundTrip() throws {
        let p = [Profile(bundleID: "a", name: "A", returnBeforeStart: true, returnAfterCommit: false, language: "de"),
                 Profile(bundleID: "b", name: "B")]
        XCTAssertEqual(try ProfileFile.decode(ProfileFile.encode(p)), p)
    }
    func testReactivateAfterSwitchIsOptionalAndRoundTrips() throws {
        let old = #"{"profiles":[{"bundle_id":"a","name":"A","return_before_start":false,"return_after_commit":false,"language":null}]}"#
        XCTAssertEqual(try ProfileFile.decode(Data(old.utf8)).first?.reactivateAfterSwitch, false)
        let p = [Profile(bundleID: "w", name: "Wow", reactivateAfterSwitch: true)]
        XCTAssertEqual(try ProfileFile.decode(ProfileFile.encode(p)), p)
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
    }
    func testDuplicateBundleID() {
        let one = #"{"bundle_id":"a","name":"A","return_before_start":false,"return_after_commit":false}"#
        XCTAssertThrowsError(try ProfileFile.decode(Data(#"{"profiles":[\#(one),\#(one)]}"#.utf8)))
    }
    func testMissingFileMeansNoProfiles() throws {
        XCTAssertEqual(try ProfileFile.load(from: URL(fileURLWithPath: "/nonexistent/x.json")), [])
    }
}

import XCTest
@testable import DivaCore

final class IMEInstallTests: XCTestCase {
    func testSameVersionKnownToSystemTouchesNothing() {
        XCTAssertEqual(imeInstallPlan(installedVersion: "261118.2251", bundledVersion: "261118.2251", knownToSystem: true),
                       IMEInstallPlan(copy: false, register: false))
    }
    func testNewerBundleReplacesFilesButDoesNotRegisterAgain() {
        // registering again could undo that the user added the source
        XCTAssertEqual(imeInstallPlan(installedVersion: "261118.2251", bundledVersion: "261119.0001", knownToSystem: true),
                       IMEInstallPlan(copy: true, register: false))
    }
    func testOlderBundleDoesNotDowngrade() {
        XCTAssertFalse(imeInstallPlan(installedVersion: "261119.0001", bundledVersion: "261118.2251", knownToSystem: true).copy)
    }
    func testMissingInstallCopiesAndRegisters() {
        XCTAssertEqual(imeInstallPlan(installedVersion: nil, bundledVersion: "1", knownToSystem: true),
                       IMEInstallPlan(copy: true, register: true))
    }
    func testUnknownToSystemRegistersWithoutCopy() {
        XCTAssertEqual(imeInstallPlan(installedVersion: "5", bundledVersion: "5", knownToSystem: false),
                       IMEInstallPlan(copy: false, register: true))
    }
    func testEarlyTimestampVersionCountsAsOlder() {
        XCTAssertTrue(imeInstallPlan(installedVersion: "20261118225113", bundledVersion: "261118.2302", knownToSystem: true).copy)
    }
    func testVersionComparesByComponent() {
        XCTAssertTrue(BundleVersion("9.10") < BundleVersion("10.2"))
        XCTAssertTrue(BundleVersion("2.9") < BundleVersion("2.10"))
        XCTAssertFalse(BundleVersion("3") < BundleVersion("3.0"))
    }
    func testEqualityAgreesWithTheOrder() {
        XCTAssertEqual(BundleVersion("3"), BundleVersion("3.0"))
        XCTAssertEqual(BundleVersion("3.0.0"), BundleVersion("3"))
        XCTAssertNotEqual(BundleVersion("3"), BundleVersion("3.1"))
        XCTAssertEqual(BundleVersion(nil), BundleVersion("0"))
    }

    // The bytes around an entry as they appear in the real cache (strings(1) of the stale one).
    private func cache(_ entries: [(id: String, path: String)]) -> Data {
        var d = Data([0x62, 0x70, 0x6c, 0x00, 0x01])
        for e in entries { d += Data(e.id.utf8) + Data([0x00, 0x57]) + Data(e.path.utf8) + Data([0x00, 0x6d]) }
        return d
    }
    private let ime = "/Users/u/Library/Input Methods/DivaIME.app"

    func testSettingsCacheWithoutDivaIsStale() {
        // a cache that lists only the removed spike, no Diva
        let stale = cache([("de.stroborobo.inputmethod.DivaSpike", "/Users/u/Library/Input Methods/DivaSpike.app")])
        XCTAssertTrue(settingsCacheIsStale(stale, imeBundlePath: ime))
    }
    func testSettingsCacheListingDivaIsKept() {
        let fresh = cache([("com.apple.inputmethod.Korean", "/System/Library/Input Methods/KoreanIM.app"),
                           ("de.stroborobo.inputmethod.Diva", ime)])
        XCTAssertFalse(settingsCacheIsStale(fresh, imeBundlePath: ime))
    }
    func testMissingSettingsCacheIsNotStale() {
        XCTAssertFalse(settingsCacheIsStale(nil, imeBundlePath: ime))
    }
}

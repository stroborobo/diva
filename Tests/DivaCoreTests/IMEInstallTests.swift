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
}

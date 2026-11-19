import XCTest
@testable import DivaCore

final class FieldTrackerTests: XCTestCase {
    func testAClientAttachedBeforeAndDetachedSinceIsNoField() {
        var t = FieldTracker()
        t.activate(1, app: "claude", at: 0)
        t.deactivate(1)
        t.begin()
        XCTAssertNil(t.fieldApp) // was: still "attached" from the Claude app
    }

    func testAClientStillAttachedAtBeginCounts() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0)
        t.begin()
        XCTAssertEqual(t.fieldApp, "textedit")
    }

    func testAToggleAfterBeginCountsAsTheField() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 1.0)
        t.deactivate(2)
        XCTAssertEqual(t.fieldApp, "wow")
    }

    func testEndForgetsTheField() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 1.0)
        t.deactivate(2)
        t.end()
        t.begin()
        XCTAssertNil(t.fieldApp)
        XCTAssertNil(t.target)
    }

    func testAnActivateAndDeactivatePairIsNoFocusLoss() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 0.5)
        t.activate(2, app: "wow", at: 10.000)
        t.deactivate(2)
        XCTAssertFalse(t.isFocusLoss(2, at: 10.002))
        // also when the activate comes right after the deactivate
        XCTAssertFalse(t.isFocusLoss(2, at: 9.9))
    }

    func testADeactivateWithoutActivateNearbyIsAFocusLoss() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 0.5)
        t.deactivate(2)
        XCTAssertTrue(t.isFocusLoss(2, at: 3.0))
    }

    func testAnotherFieldInTheSameAppIsAFocusLossAndKeepsTheTarget() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0.5)
        t.begin()
        t.deactivate(1)
        t.activate(3, app: "textedit", at: 2.01) // a new client: another field
        XCTAssertTrue(t.isFocusLoss(1, at: 2.0))
        XCTAssertEqual(t.target, 1) // the text so far goes into the first field
    }

    func testNoFocusLossOutsideADictation() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0.5)
        t.deactivate(1)
        XCTAssertFalse(t.isFocusLoss(1, at: 5))
    }
}

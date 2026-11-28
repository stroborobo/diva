import XCTest
@testable import DivaCore

/// The input method's side of "the app died during a dictation": it must end
/// the dictation by itself, but not at the first missed look.
final class AppWatchTests: XCTestCase {
    func testAnAliveAppNeverEndsTheDictation() {
        var w = AppWatch()
        for _ in 0..<10 { XCTAssertFalse(w.observe(appAlive: true)) }
    }

    func testTheDictationEndsAfterMissesInARow() {
        var w = AppWatch()
        for _ in 1..<AppWatch.missesToEnd { XCTAssertFalse(w.observe(appAlive: false)) }
        XCTAssertTrue(w.observe(appAlive: false))
    }

    func testASingleMissIsForgottenWhenTheAppAnswersAgain() {
        var w = AppWatch()
        XCTAssertFalse(w.observe(appAlive: false))
        XCTAssertFalse(w.observe(appAlive: true))
        XCTAssertFalse(w.observe(appAlive: false))
    }
}

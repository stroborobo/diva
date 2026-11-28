import XCTest
@testable import DivaCore

final class FirstFailureOnlyTests: XCTestCase {
    func testOnlyTheFirstFailureOfASeriesIsLogged() {
        var f = FirstFailureOnly()
        XCTAssertEqual([true, true, true].map { f.shouldLog(failed: $0) }, [true, false, false])
    }

    func testASuccessStartsANewSeries() {
        var f = FirstFailureOnly()
        XCTAssertEqual([true, false, true, true].map { f.shouldLog(failed: $0) }, [true, false, true, false])
    }

    func testSuccessesAreNeverLogged() {
        var f = FirstFailureOnly()
        XCTAssertEqual([false, false].map { f.shouldLog(failed: $0) }, [false, false])
    }
}

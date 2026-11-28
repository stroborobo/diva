import DivaCore
import XCTest

final class LogTests: XCTestCase {
    func testPollsShowsEachReplyAsOneCharacter() {
        XCTAssertEqual(DivaLog.polls(["", nil, "other", "app"], target: "app"), "0-x1")
        XCTAssertEqual(DivaLog.polls([], target: "app"), "")
    }

    func testTimestampHasMillisecondsAndIsStable() {
        let date = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(DivaLog.timestamp(date), DivaLog.timestamp(date))
        XCTAssertEqual(DivaLog.timestamp(date).count, "2026-11-28 14:37:07.183".count)
    }
}

import XCTest
@testable import DivaCore

final class SegmenterTests: XCTestCase {
    private let words = [Word(text: "a", start: 0, end: 1), Word(text: "b", start: 2, end: 3),
                         Word(text: "c", start: 6, end: 7), Word(text: "d", start: 9, end: 10)]

    func testShortSegmentConfirmsNothing() {
        XCTAssertNil(Segmenter.confirmation(words: words, segmentDuration: 7.9))
    }
    func testConfirmsWordsEndingBeforeTheVolatileTail() {
        let c = Segmenter.confirmation(words: words, segmentDuration: 10.5)
        XCTAssertEqual(c?.words.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(c?.cutTime, 7)
    }
    func testPrefersCuttingInAPause() {
        let w = [Word(text: "a", start: 0, end: 1), Word(text: "b", start: 1.5, end: 2),
                 Word(text: "c", start: 2.02, end: 4), Word(text: "d", start: 4.02, end: 10)]
        let c = Segmenter.confirmation(words: w, segmentDuration: 10.5)
        XCTAssertEqual(c?.words.map(\.text), ["a"]) // only the gap after a is a pause
        XCTAssertEqual(c?.cutTime, 1)
    }
    func testNothingStableYet() {
        XCTAssertNil(Segmenter.confirmation(words: [Word(text: "x", start: 8, end: 9)], segmentDuration: 9))
    }
    func testJoin() { XCTAssertEqual(Segmenter.join(words), "a b c d") }
}

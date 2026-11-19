import XCTest
@testable import DivaCore

final class SpeechTests: XCTestCase {
    private let chunk = Speech.chunk

    /// Rates chunks of value `i` with the given probabilities; returns the
    /// chunk values passed on.
    private func pass(_ probabilities: [Float]) -> (passed: [Int], speech: Speech) {
        var s = Speech()
        var passed: [Int] = []
        for (i, p) in probabilities.enumerated() {
            s.append([Float](repeating: Float(i), count: chunk))
            let out = s.rated(probability: p)
            passed += stride(from: 0, to: out.count, by: chunk).map { Int(out[$0]) }
        }
        return (passed, s)
    }

    func testLongSilencesAreCutToHangoverAndPreroll() {
        // speech, 6 silence chunks, speech: two after, one before are kept
        let (passed, s) = pass([0.9, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.9])
        XCTAssertEqual(passed, [0, 1, 2, 6, 7])
        XCTAssertEqual(s.speechChunks, 2)
        XCTAssertEqual(s.seconds, 2 * 4096 / 16_000)
    }

    func testShortSilencesStayWhole() {
        XCTAssertEqual(pass([0.9, 0.1, 0.1, 0.9]).passed, [0, 1, 2, 3])
    }

    func testLeadingSilenceKeepsOnlyThePreroll() {
        XCTAssertEqual(pass([0.1, 0.1, 0.1, 0.9]).passed, [2, 3])
    }

    func testNoiseBelowTheThresholdIsNotSpeech() {
        let (passed, s) = pass([0.4, 0.3, 0.45, 0.2])
        XCTAssertEqual(passed, [])
        XCTAssertEqual(s.seconds, 0)
    }

    func testAnIncompleteChunkWaitsAndIsFlushedAtTheStop() {
        var s = Speech()
        s.append([Float](repeating: 1, count: 100))
        XCTAssertNil(s.nextChunk)
        XCTAssertEqual(s.flush().count, 100)
    }
}

final class SteadyTests: XCTestCase {
    func testAChangeShowsOnlyWhenThreeDecodesAgree() {
        var s = Steady()
        XCTAssertEqual(s.update(["a"]), [])
        XCTAssertEqual(s.update(["a", "b"]), [])
        XCTAssertEqual(s.update(["a", "b"]), ["a"])
        XCTAssertEqual(s.update(["a", "b"]), ["a", "b"])
    }

    func testAWordHeardOnceInNoiseNeverShows() {
        var s = Steady()
        for _ in 0..<3 { _ = s.update(["a"]) }
        XCTAssertEqual(s.update(["a", "hm"]), ["a"])
        XCTAssertEqual(s.update(["a"]), ["a"])
        XCTAssertEqual(s.update(["a"]), ["a"])
    }

    func testAWordLostOnceStays() {
        var s = Steady()
        for _ in 0..<3 { _ = s.update(["a", "b"]) }
        XCTAssertEqual(s.update(["a"]), ["a", "b"])
        XCTAssertEqual(s.update(["a", "b"]), ["a", "b"])
    }

    func testConfirmedWordsLeaveTheShownText() {
        var s = Steady()
        for _ in 0..<3 { _ = s.update(["a", "b", "c"]) }
        s.confirmed(["a", "b"], rest: ["c"])
        XCTAssertEqual(s.shown, ["c"])
        XCTAssertEqual(s.update(["c", "d"]), ["c"])
    }

    func testConfirmedWordsTheShownTextLackedShowTheRestAtOnce() {
        var s = Steady()
        for _ in 0..<3 { _ = s.update(["a"]) }
        s.confirmed(["A", "b"], rest: ["c"])
        XCTAssertEqual(s.shown, ["c"])
    }
}

final class HearingTests: XCTestCase {
    func testNoDecodeIsDueWithoutNewSpeech() {
        var st = Hearing()
        st.append([Float](repeating: 0.5, count: Speech.chunk * 2))
        st.rated(probability: 0.9)
        st.rated(probability: 0.9)
        XCTAssertTrue(st.due)
        _ = st.decoded([Word(text: "Hallo", start: 0.1, end: 0.4)], count: st.segment.count)
        XCTAssertFalse(st.due)
        // silence past the hangover adds nothing to decode
        for _ in 0..<5 {
            st.append([Float](repeating: 0, count: Speech.chunk))
            st.rated(probability: 0.05)
        }
        let before = st.segment.count
        for _ in 0..<5 {
            st.append([Float](repeating: 0, count: Speech.chunk))
            st.rated(probability: 0.05)
        }
        XCTAssertEqual(st.segment.count, before)
        XCTAssertEqual(st.speech.seconds, 2 * 4096 / 16_000)
    }
}

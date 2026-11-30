import XCTest
@testable import DivaCore

final class SpeechTests: XCTestCase {
    private let chunk = Speech.chunkSamples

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
        XCTAssertEqual(s.seconds, 2 * Double(Speech.chunkSamples) / Double(Audio.sampleRate))
    }

    func testShortSilencesStayWhole() {
        XCTAssertEqual(pass([0.9, 0.1, 0.1, 0.9]).passed, [0, 1, 2, 3])
    }

    func testLeadingSilenceKeepsOnlyThePreroll() {
        XCTAssertEqual(pass([0.1, 0.1, 0.1, 0.9]).passed, [2, 3])
    }

    func testAPressWithoutSpeechPassesNothingOnAtTheStop() {
        var s = Speech()
        s.append([Float](repeating: 0.5, count: Speech.chunkSamples / 2)) // 0.2 s, not even a chunk
        XCTAssertEqual(s.flush(), [])
        var h = Hearing()
        h.append([Float](repeating: 0.5, count: Speech.chunkSamples / 2))
        h.flush()
        XCTAssertTrue(h.segment.isEmpty)
    }

    func testTheTailAfterSpeechStillGoesOnAtTheStop() {
        var s = Speech()
        s.append([Float](repeating: 0.5, count: Speech.chunkSamples + 100))
        _ = s.rated(probability: 0.9)
        XCTAssertEqual(s.flush().count, 100)
    }

    func testNoiseBelowTheThresholdIsNotSpeech() {
        let (passed, s) = pass([0.4, 0.3, 0.45, 0.2])
        XCTAssertEqual(passed, [])
        XCTAssertEqual(s.seconds, 0)
    }

    func testAnIncompleteChunkWaitsAndIsFlushedAtTheStop() {
        var s = Speech()
        s.append([Float](repeating: 1, count: Speech.chunkSamples))
        _ = s.rated(probability: 0.9) // speech came before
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
        st.append([Float](repeating: 0.5, count: Speech.chunkSamples * 2))
        st.rated(probability: 0.9)
        st.rated(probability: 0.9)
        XCTAssertTrue(st.due)
        _ = st.decoded([Word(text: "Hallo", start: 0.1, end: 0.4)], count: st.segment.count)
        XCTAssertFalse(st.due)
        // silence past the hangover adds nothing to decode
        for _ in 0..<5 {
            st.append([Float](repeating: 0, count: Speech.chunkSamples))
            st.rated(probability: 0.05)
        }
        let before = st.segment.count
        for _ in 0..<5 {
            st.append([Float](repeating: 0, count: Speech.chunkSamples))
            st.rated(probability: 0.05)
        }
        XCTAssertEqual(st.segment.count, before)
        XCTAssertEqual(st.speech.seconds, 2 * Double(Speech.chunkSamples) / Double(Audio.sampleRate))
    }

    /// 16 words, 0.4 s long, one every 0.6 s: 9.4 s of speech with a pause after each word.
    private let words = (0..<16).map { i in Word(text: "w\(i)", start: Double(i) * 0.6, end: Double(i) * 0.6 + 0.4) }

    private func speaking(seconds: Double) -> Hearing {
        var h = Hearing()
        h.append([Float](repeating: 0.5, count: Int(seconds * Double(Audio.sampleRate))))
        while h.nextChunk != nil { h.rated(probability: 0.9) }
        return h
    }

    func testDecodedShowsNothingConfirmedInAShortSegment() {
        var h = speaking(seconds: 3)
        let out = h.decoded(Array(words.prefix(3)), count: h.segment.count)
        XCTAssertEqual(out.confirmed, "")
        // the marked text waits for three agreeing decodes
        XCTAssertEqual(out.marked, "")
        _ = h.decoded(Array(words.prefix(3)), count: h.segment.count)
        XCTAssertEqual(h.decoded(Array(words.prefix(3)), count: h.segment.count).marked, "w0 w1 w2")
    }

    func testDecodedConfirmsWordsOfALongSegmentOnTheSecondAgreeingDecodeAndDropsTheirAudio() {
        var h = speaking(seconds: 10.5)
        let count = h.segment.count
        XCTAssertEqual(h.decoded(words, count: count).confirmed, "")
        let out = h.decoded(words, count: count)
        XCTAssertEqual(out.confirmed, (0..<12).map { "w\($0)" }.joined(separator: " "))
        XCTAssertLessThan(h.segment.count, count)
        XCTAssertEqual(h.windowing.windows, 1)
    }

    func testFinishReturnsTheDecodeWithTheMostWordsAfterTheConfirmedText() {
        var h = Hearing()
        XCTAssertEqual(h.finish(decodes: [Array(words.prefix(1)), Array(words.prefix(2))]), "w0 w1")
        XCTAssertEqual(h.finish(decodes: []), "w0 w1") // nothing decoded: what was marked stays
    }

    func testFinishAppendsTheRestToWhatWasConfirmed() {
        var h = speaking(seconds: 10.5)
        let count = h.segment.count
        _ = h.decoded(words, count: count)
        _ = h.decoded(words, count: count)
        // the decode of the audio after the seam, with more words than the marked text so far
        let rest = (0..<6).map { Word(text: "x\($0)", start: 5 + Double($0) * 0.5, end: 5.3 + Double($0) * 0.5) }
        let text = h.finish(decodes: [rest])
        XCTAssertEqual(text, (0..<12).map { "w\($0)" }.joined(separator: " ") + " x0 x1 x2 x3 x4 x5")
    }
}

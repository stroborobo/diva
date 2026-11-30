import XCTest
@testable import DivaCore

final class TonesTests: XCTestCase {
    func testWarningSoundsLikeAborted() {
        XCTAssertEqual(ToneSynth.samples(.warning), ToneSynth.samples(.aborted))
        XCTAssertNotEqual(ToneSynth.samples(.command), ToneSynth.samples(.aborted))
    }

    func testPeakIsTheSpecifiedShareOfFullScale() throws {
        for (tone, peak) in [(Tone.start, 0.40), (.end, 0.40), (.aborted, 0.23), (.command, 0.40)] {
            let top = ToneSynth.samples(tone).map { abs(Double($0)) }.max() ?? 0
            XCTAssertEqual(top, peak, accuracy: 0.001, "\(tone)")
        }
    }

    func testDurationsFollowTheDecayToMinus50dB() throws {
        // attack + 50 dB / rate; aborted: 150 ms hold at 0.03 dB/ms first.
        let expected: [(Tone, Double)] = [(.start, 8 + 50 / 0.16), (.end, 25 + 50 / 0.13),
                                          (.aborted, 8 + 150 + (50 - 4.5) / 0.12),
                                          (.command, 140 + 8 + 50 / 0.18)]
        for (tone, ms) in expected {
            let count = ToneSynth.samples(tone).count
            XCTAssertEqual(Double(count) / 44.1, ms, accuracy: 1, "\(tone)")
        }
    }

    func testAttackStartsAtSilenceAndEndsQuiet() throws {
        for tone in [Tone.start, .end, .aborted] {
            let s = ToneSynth.samples(tone)
            XCTAssertEqual(s[0], 0)
            XCTAssertLessThan(abs(s[s.count - 1]), 0.01, "\(tone)")
        }
    }

    func testWavHeaderAndSize() throws {
        let wav = ToneSynth.wav(.start)
        let n = ToneSynth.samples(.start).count
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: wav[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(wav.count, 44 + n * 2)
    }
}

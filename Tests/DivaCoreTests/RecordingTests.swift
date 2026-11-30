import XCTest
@testable import DivaCore

final class RecordingTests: XCTestCase {
    func testWavHeaderAndSamples() {
        let d = Recording.wav([0, 1, -1])
        XCTAssertEqual(d.count, 44 + 6)
        XCTAssertEqual(String(data: d.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: d.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(Array(d.suffix(6)), [0, 0, 0xFF, 0x7F, 0x01, 0x80]) // 0, 32767, -32767
    }

    func testFilesOlderThanThirtyDaysExpire() {
        let now = Recording.stemFormat.date(from: "2026-11-30 120000")!
        let names = ["2026-10-31 115959.wav", "2026-10-31 115959.txt", "2026-10-31 120001.wav",
                     "2026-11-30 100000.txt", "notes.txt", "2026-10-01 abc.wav", "2026-10-01 101010.mp3"]
        XCTAssertEqual(Recording.expired(names, now: now), ["2026-10-31 115959.wav", "2026-10-31 115959.txt"])
    }

    func testTranscriptLines() {
        let t = Recording.transcript(start: Date(timeIntervalSince1970: 0), audioSeconds: 2.04, windows: 1, language: nil,
                                     results: [.init(audioSeconds: 1.5, confirmed: "", marked: "Hallo")],
                                     committed: "Hallo Welt")
        let lines = t.split(separator: "\n")
        XCTAssertTrue(lines[0].hasSuffix("2.0 s audio, 1 windows, language auto"))
        XCTAssertEqual(lines[1], "   1.50 s | confirmed:  | marked: Hallo")
        XCTAssertEqual(lines[2], "final committed: Hallo Welt")
    }
}

import XCTest
@testable import DivaCore

/// Windowing driven like Recognizer drives it, with a fake recognizer that
/// hears the words of a known script: a word counts as heard when its middle
/// lies in the segment, and the first word heard is written with a capital,
/// as a real recognizer writes a sentence start.
final class WindowingTests: XCTestCase {
    /// 120 words "w0" … "w119", 0.3 s long, one every 0.4 s, a longer pause every 7th.
    private let script: [Word] = (0..<120).map { i in
        let start = Double(i) * 0.4 + Double(i / 7) * 0.3
        return Word(text: "w\(i)", start: start, end: start + 0.3)
    }

    private func hear(_ from: Double, _ to: Double, skipping skipped: Set<String> = []) -> [Word] {
        let heard = script.filter { ($0.start + $0.end) / 2 >= from && $0.end <= to && !skipped.contains($0.text) }
        return heard.enumerated().map { i, w in
            Word(text: i == 0 ? w.text.uppercased() : w.text, start: w.start - from, end: w.end - from)
        }
    }

    /// Feeds the script in steps of `step` seconds; `glitch` may change one decode.
    private func dictate(step: Double = 0.25, glitch: (Int, Double, Double) -> Set<String> = { _, _, _ in [] }) -> Windowing {
        var w = Windowing()
        var segmentStart = 0.0
        let total = script.last!.end + 0.2
        var now = step, decodeIndex = 0
        while now < total {
            let words = hear(segmentStart, now, skipping: glitch(decodeIndex, segmentStart, now))
            segmentStart += w.update(words: words, segmentDuration: now - segmentStart)
            now += step
            decodeIndex += 1
        }
        w.finish(decodes: [hear(segmentStart, total + 1)])
        return w
    }

    private func finalText(_ w: Windowing) -> String { w.text.confirmed + w.text.marked }
    private var expected: String { script.map(\.text).joined(separator: " ") }

    func testEveryWordOnceAndNoCapitalAfterASeam() {
        let w = dictate()
        XCTAssertGreaterThan(w.windows, 2, "the script must span several windows")
        // Only the very first word is a sentence start.
        XCTAssertEqual(finalText(w), "W0" + expected.dropFirst(2))
    }

    func testADecodeThatSkipsAPhraseLosesNothing() {
        // Every 9th decode skips three words in the middle of the segment.
        let w = dictate { i, from, to in
            guard i % 9 == 0 else { return [] }
            let mid = self.script.filter { $0.start > from + 3 && $0.end < to - 3 }.prefix(3)
            return Set(mid.map(\.text))
        }
        XCTAssertEqual(finalText(w), "W0" + expected.dropFirst(2))
    }

    func testTwoDecodesInARowThatSkipTheSamePhraseLoseNothing() {
        // Decodes 30 and 31 both skip the start of the segment's new words.
        let w = dictate { i, from, to in
            guard i == 30 || i == 31 else { return [] }
            let new = self.script.filter { $0.start > from + Windowing.context && $0.end < to - 3 }.prefix(6)
            return Set(new.map(\.text))
        }
        XCTAssertEqual(finalText(w), "W0" + expected.dropFirst(2))
    }

    /// A 11.3 s segment of words without pauses, decoded twice: everything up
    /// to "dann" (8.0–8.3 s) is confirmed, "erzähle" (8.35 s) is not.
    private func confirmUpToDann() -> (Windowing, drop: Double) {
        var w = Windowing()
        var ws = (0..<22).map { Word(text: "x\($0)", start: 0.3 + Double($0) * 0.35, end: 0.6 + Double($0) * 0.35) }
        ws.append(Word(text: "dann", start: 8.0, end: 8.3))
        ws.append(Word(text: "erzähle", start: 8.35, end: 8.9))
        _ = w.update(words: ws, segmentDuration: 11.3)
        let drop = w.update(words: ws, segmentDuration: 11.3)
        XCTAssertEqual(w.confirmed.last?.text, "dann")
        return (w, drop)
    }

    func testTheLastConfirmedWordHeardAgainAfterTheSeamIsDropped() {
        var (w, drop) = confirmUpToDann()
        // The next decode hears "dann" a little later, its middle past the seam.
        let again = [Word(text: "Dann", start: 8.2 - drop, end: 8.6 - drop),
                     Word(text: "erzähle", start: 8.65 - drop, end: 9.1 - drop)]
        _ = w.update(words: again, segmentDuration: 11.5 - drop)
        XCTAssertEqual(w.text.marked, " erzähle")
    }

    func testTheLastConfirmedWordHeardAgainRightAtItsEndIsDropped() {
        var (w, drop) = confirmUpToDann()
        // Measured: a re-decode moves a short word by two frames, to start where it ended.
        let again = [Word(text: "dann", start: 8.3 - drop, end: 8.46 - drop),
                     Word(text: "erzähle", start: 8.46 - drop, end: 9.0 - drop)]
        _ = w.update(words: again, segmentDuration: 11.5 - drop)
        XCTAssertEqual(w.text.marked, " erzähle")
    }

    /// By audio time, not by text: the repeat is written differently (30 Nov: a repeated word at a cut).
    func testAWordHeardAgainIsDroppedWhateverItIsWritten() {
        var (w, drop) = confirmUpToDann()
        let again = [Word(text: "Dan,", start: 8.1 - drop, end: 8.5 - drop),
                     Word(text: "erzähle", start: 8.65 - drop, end: 9.1 - drop)]
        _ = w.update(words: again, segmentDuration: 11.5 - drop)
        XCTAssertEqual(w.text.marked, " erzähle")
    }

    func testAWordSaidTwiceAcrossTheSeamStays() {
        var (w, drop) = confirmUpToDann()
        let twice = [Word(text: "dann", start: 8.55 - drop, end: 8.85 - drop),
                     Word(text: "erzähle", start: 8.9 - drop, end: 9.4 - drop)]
        _ = w.update(words: twice, segmentDuration: 11.5 - drop)
        XCTAssertEqual(w.text.marked, " dann erzähle")
    }

    /// After the cut at "dann", the decode that cut wrote "erzähle" in lower
    /// case; a later decode starting at the seam writes it with a capital.
    private func capitalAfterTheSeam(lastConfirmed: String = "dann", cutWrote: String = "erzähle") -> String {
        var w = Windowing()
        var ws = (0..<22).map { Word(text: "x\($0)", start: 0.3 + Double($0) * 0.35, end: 0.6 + Double($0) * 0.35) }
        ws.append(Word(text: lastConfirmed, start: 8.0, end: 8.3))
        ws.append(Word(text: cutWrote, start: 8.6, end: 9.1))
        _ = w.update(words: ws, segmentDuration: 11.3)
        let drop = w.update(words: ws, segmentDuration: 11.3)
        let capital = cutWrote.prefix(1).uppercased() + cutWrote.dropFirst()
        _ = w.update(words: [Word(text: capital, start: 8.6 - drop, end: 9.1 - drop)], segmentDuration: 11.5 - drop)
        return w.text.marked
    }

    func testACapitalTheModelAddsAtTheSeamIsUndone() {
        XCTAssertEqual(capitalAfterTheSeam(), " erzähle")
    }

    func testACapitalAfterASentenceEndStays() {
        XCTAssertEqual(capitalAfterTheSeam(lastConfirmed: "dann."), " Erzähle")
    }

    func testACapitalTheModelAlsoWroteWithContextStays() {
        XCTAssertEqual(capitalAfterTheSeam(cutWrote: "Eingabequelle"), " Eingabequelle")
    }

    func testFinishKeepsTheMarkedTextWhenEveryLastDecodeSkipped() {
        var w = Windowing()
        let all = (0..<5).map { Word(text: "w\($0)", start: Double($0), end: Double($0) + 0.5) }
        _ = w.update(words: all, segmentDuration: 5)
        w.finish(decodes: [[all[4]]])
        XCTAssertEqual(finalText(w), "w0 w1 w2 w3 w4")
    }

    func testFinishTakesTheDecodeWithTheMostNewWords() {
        var w = Windowing()
        let all = [Word(text: "a", start: 0, end: 0.3), Word(text: "b", start: 0.4, end: 0.7)]
        w.finish(decodes: [[all[1]], all, []])
        XCTAssertEqual(finalText(w), "a b")
    }
}

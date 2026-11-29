import XCTest
@testable import DivaCore

final class TranslationTests: XCTestCase {
    private func gate(_ confirmed: String, _ volatile: String, heard: Double = 2) -> (KeywordGate.Result, KeywordGate) {
        var g = KeywordGate()
        return (g.filter(confirmed: confirmed, volatile: volatile, speechHeard: heard), g)
    }

    func testKeywordsInAnyCaseWithPunctuation() {
        for (said, rest) in [("French hello there", "hello there"), ("french, hello there", "hello there"),
                             ("FRENCH. Hello there", "Hello there"), ("Französisch: hello there", "hello there"),
                             ("  französisch hello there", "hello there"), ("French - hello there", "hello there")] {
            let (r, _) = gate("", said)
            XCTAssertTrue(r.keywordHeard, said)
            XCTAssertEqual(r.confirmed + r.volatile, rest, said)
        }
    }

    func testKeywordOnlyLeavesNothing() {
        let (r, _) = gate("", " French")
        XCTAssertTrue(r.keywordHeard)
        XCTAssertEqual(r.confirmed + r.volatile, "")
    }

    func testKeywordSplitAcrossConfirmedAndVolatile() {
        let (r, _) = gate("French", " guten Tag")
        XCTAssertTrue(r.keywordHeard)
        XCTAssertEqual(r.confirmed, "")
        XCTAssertEqual(r.volatile, "guten Tag")
    }

    func testOnlyAWholeWordCounts() {
        for said in ["Frenchman is here", "Frenchs", "I said French", "Fr"] {
            let (r, _) = gate("", said)
            XCTAssertFalse(r.keywordHeard, said)
            XCTAssertEqual(r.volatile, said)
        }
    }

    func testOnlyTheFirstShownTextIsChecked() {
        var g = KeywordGate()
        // Too little speech, or no text yet: not checked.
        XCTAssertFalse(g.filter(confirmed: "", volatile: "French hi", speechHeard: 1.0).keywordHeard)
        XCTAssertFalse(g.filter(confirmed: "", volatile: "", speechHeard: 2).keywordHeard)
        // The first shown text has no keyword; a later one does: untranslated.
        XCTAssertFalse(g.filter(confirmed: "", volatile: " Hello", speechHeard: 2).keywordHeard)
        let r = g.filter(confirmed: "", volatile: " Hello French", speechHeard: 3)
        XCTAssertFalse(r.keywordHeard)
        XCTAssertEqual(r.volatile, " Hello French")
        XCTAssertFalse(g.filter(confirmed: "French x", volatile: "", speechHeard: 4).keywordHeard)
    }

    func testKeywordStaysOutOfLaterRecognitions() {
        var g = KeywordGate()
        XCTAssertTrue(g.filter(confirmed: "", volatile: "French guten", speechHeard: 2).keywordHeard)
        let r = g.filter(confirmed: "French guten Tag", volatile: " zusammen", speechHeard: 3)
        XCTAssertFalse(r.keywordHeard)
        XCTAssertEqual(r.confirmed, "guten Tag")
        XCTAssertEqual(r.volatile, " zusammen")
        XCTAssertEqual(g.stripped("French guten Tag zusammen"), "guten Tag zusammen")
    }

    func testStrippedLeavesTextAloneWithoutKeyword() {
        var g = KeywordGate()
        _ = g.filter(confirmed: "", volatile: "Hello", speechHeard: 2)
        XCTAssertEqual(g.stripped("Hello French"), "Hello French")
    }

    // MARK: rules

    private func listening() -> AppState {
        var s = AppState(ownBundleID: "me")
        s.model = .ready; s.microphone = .granted; s.inputSourceReady = true
        for e: Event in [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)] {
            s = reduce(s, e).0
        }
        return s
    }

    func testKeywordStartsTranslation() {
        let (s, fx) = reduce(listening(), .translationKeywordHeard)
        XCTAssertEqual(s.dictation?.translateTo, "fr")
        XCTAssertEqual(fx, [])
    }

    func testKeywordIsIgnoredAfterCommittedText() {
        var s = listening()
        s.dictation?.committed = "x"
        XCTAssertNil(reduce(s, .translationKeywordHeard).0.dictation?.translateTo)
    }

    func testTranslatingCommitsNothingAndRequestsTranslation() {
        let s = reduce(listening(), .translationKeywordHeard).0
        let (n, fx) = reduce(s, .textRecognized(confirmed: "guten Tag", volatile: " zusammen", speechHeard: 3))
        XCTAssertEqual(fx, [.translationRequested(target: "fr", confirmed: "guten Tag", volatile: " zusammen")])
        XCTAssertEqual(n.dictation?.committed, "")
    }

    func testTranslationReplacesTheMarkedText() {
        let s = reduce(listening(), .translationKeywordHeard).0
        var (n, fx) = reduce(s, .translationReady("Bonjour"))
        XCTAssertEqual(fx, [.markedTextShown("Bonjour")])
        XCTAssertEqual(n.dictation?.marked, "Bonjour")
        (n, fx) = reduce(n, .translationReady(""))
        XCTAssertEqual(fx, [.markedTextShown("…")])
        // without translation, a late result is ignored
        XCTAssertEqual(reduce(listening(), .translationReady("x")).1, [])
    }

    func testFailureWarnsAndGoesOnUntranslated() {
        let s = reduce(listening(), .translationKeywordHeard).0
        let (n, fx) = reduce(s, .translationFailed("French not installed"))
        XCTAssertEqual(fx, [.warningTonePlayed])
        XCTAssertNil(n.dictation?.translateTo)
        XCTAssertEqual(reduce(n, .translationFailed("again")).1, [])
        let (_, more) = reduce(n, .textRecognized(confirmed: "a", volatile: " b", speechHeard: 3))
        XCTAssertEqual(more, [.textCommittedIntoField("a"), .markedTextShown(" b")])
    }

    func testStopThenFinalTranslationCommitsAndEnds() {
        var s = AppState(ownBundleID: "me", profiles: [Profile(bundleID: "app", name: "A", keyAfterCommit: .return)])
        s.model = .ready; s.microphone = .granted; s.inputSourceReady = true; s.accessibility = true
        for e: Event in [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true),
                         .translationKeywordHeard, .hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva")] {
            s = reduce(s, e).0
        }
        XCTAssertEqual(s.dictation?.status, .committing)
        // the plain final text does not end a translated dictation
        XCTAssertNotNil(reduce(s, .finalTextRecognized(rest: "x")).0.dictation)
        let (n, fx) = reduce(s, .finalTranslationReady("Bonjour tout le monde"))
        XCTAssertNil(n.dictation)
        XCTAssertEqual(fx, [.textCommittedIntoField("Bonjour tout le monde"), .inputSourceRestored("de"), .keyPressed(.return)])
    }

    func testFailureWhileCommittingFallsBackToPlainCommit() {
        var s = reduce(listening(), .translationKeywordHeard).0
        s = reduce(s, .hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva")).0
        let (n, fx) = reduce(s, .translationFailed("x"))
        XCTAssertEqual(fx, [.warningTonePlayed])
        XCTAssertEqual(reduce(n, .finalTextRecognized(rest: "guten Tag")).1,
                       [.textCommittedIntoField("guten Tag"), .inputSourceRestored("de")])
    }

    func testFocusLeavingWhileTranslatingCommitsTheTranslationShown() {
        var s = reduce(listening(), .translationKeywordHeard).0
        s = reduce(s, .translationReady("Bonjour")).0
        XCTAssertEqual(reduce(s, .focusLeft).1, [.textCommittedIntoField("Bonjour"), .inputSourceRestored("de"), .recognitionDiscarded])
    }
}

final class TranslationQueueTests: XCTestCase {
    private func job(_ d: Int, _ t: String) -> TranslationQueue.Job { .init(dictation: d, target: "fr", text: t) }

    func testOnlyTheNewestWaitsAndOneRunnerRuns() {
        var q = TranslationQueue()
        XCTAssertTrue(q.request(job(1, "a")))
        XCTAssertFalse(q.request(job(1, "b")))
        XCTAssertFalse(q.request(job(1, "c")))
        XCTAssertEqual(q.next(for: 1), job(1, "c"))
        XCTAssertNil(q.next(for: 1))
        // the runner ended: the next request starts a new one
        XCTAssertTrue(q.request(job(1, "d")))
    }

    func testARequestOfANewDictationSurvivesTheOldRunner() {
        var q = TranslationQueue()
        XCTAssertTrue(q.request(job(1, "a")))
        XCTAssertEqual(q.next(for: 1), job(1, "a"))
        // dictation 2 asks while the old runner still translates
        XCTAssertTrue(q.request(job(2, "x")))
        XCTAssertNil(q.next(for: 1))
        XCTAssertEqual(q.next(for: 2), job(2, "x"))
    }
}

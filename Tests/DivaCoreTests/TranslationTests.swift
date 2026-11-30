import XCTest
@testable import DivaCore

final class VoiceCommandTests: XCTestCase {
    private func command(_ text: String) -> (TranslationCommand, String?, String)? {
        if case let .command(c, l, r) = VoiceCommand.parse(text) { return (c, l, r) }
        return nil
    }

    func testTheCommandsInTheirVariants() {
        let cases: [(String, TranslationCommand, String?)] = [
            ("Diva, translate to French.", .once, "fr"),
            ("diva translate this into Spanish", .once, "es"),
            ("Diva, in German", .once, "de"),
            ("Diva, please translate to French", .once, "fr"),
            ("Diva, always translate to Japanese", .always, "ja"),
            ("Diva, translate everything to French", .always, "fr"),
            ("Diva, keep translating to French", .always, "fr"),
            ("Diva, from now on translate to French", .always, "fr"),
            ("Diva, switch to Italian", .always, "it"),
            ("Diva, translation on", .keywordsOn, nil),
            ("Diva, turn on translation", .keywordsOn, nil),
            ("Diva, turn translation on", .keywordsOn, nil),
            ("Diva, start translating", .keywordsOn, nil),
            ("Diva, enable translation", .keywordsOn, nil),
            ("Diva, translation off", .off, nil),
            ("Diva, turn off translation", .off, nil),
            ("Diva, turn translation off", .off, nil),
            ("Diva, stop translating", .off, nil),
            ("Diva, translation stop", .off, nil),
            ("Diva, disable translation", .off, nil),
            ("Diva, no more translation", .off, nil),
            ("Diva, translation an", .keywordsOn, nil),
            ("Diva, turn an translation", .keywordsOn, nil),
            ("Diva, translation aus", .off, nil),
            ("Diva, translation auf", .off, nil),
            ("Diva, turn translation aus", .off, nil),
            ("Diver, translate to French", .once, "fr"),
            ("Diver Translation aus", .off, nil),
            ("Deva, translate to French", .once, "fr"),
            ("Diwa. Translate to French", .once, "fr"),
        ]
        for (said, c, l) in cases {
            let r = command(said)
            XCTAssertEqual(r?.0, c, said)
            XCTAssertEqual(r?.1, l, said)
            XCTAssertEqual(r?.2, "", said)
        }
    }

    func testTheTextAfterTheCommandIsTheDictation() {
        XCTAssertEqual(command("Diva, translate to French. Hello there")?.2, "Hello there")
        XCTAssertEqual(command("Diva, translate to French please, hello")?.2, "hello")
        XCTAssertEqual(command("Diva, translation off and so on")?.2, "and so on")
    }

    func testWithoutTheWakeWordNothingIsACommand() {
        for said in ["French, hello", "translate to French", "Divan, translate to French", "Hello Diva"] {
            XCTAssertEqual(VoiceCommand.parse(said), .notCommand, said)
        }
    }

    func testAStartThatCouldGrowWaits() {
        for said in ["Diva", "Diva,", "Diva, trans", "Diva, translate", "Diva, translate to", "Diva, always translate",
                     "Diva, turn", "Diva, from now on translate to", "Diva, no more"] {
            XCTAssertEqual(VoiceCommand.parse(said), .incomplete, said)
        }
    }

    func testUnfinishedIntoAndWakeWordStillGrow() {
        for said in ["Diva, translate in", "Diva, translate int", "Diva, switch to Fre", "Diva, translate to Fr"] {
            XCTAssertEqual(VoiceCommand.parse(said), .incomplete, said)
        }
        for said in ["Di", "De", "Dee", "D"] { XCTAssertEqual(VoiceCommand.parse(said), .growingWake, said) }
        // a full word that is no wake word, or more text after it, is not growing
        XCTAssertEqual(VoiceCommand.parse("Dove"), .notCommand)
        XCTAssertEqual(VoiceCommand.parse("Di hello"), .notCommand)
        XCTAssertEqual(VoiceCommand.parse("Di "), .growingWake)
    }

    func testUnknownThingsAreNotUnderstood() {
        for said in ["Diva, translate to Klingon", "Diva, French is great"] {
            XCTAssertEqual(VoiceCommand.parse(said), .notUnderstood, said)
        }
    }

    /// Spec 0.4.9: a wake form without a core word, or a long text, is ordinary text.
    func testAWakeFormWithoutACoreWordOrInALongTextIsText() {
        for said in ["Diva is great", "Diva, dance", "Diva, in the morning", "Die war gut", "Diver is a bird",
                     "Diver, translate the whole thing into French was what he said then",
                     "Diva, translate to Klingon and then some more words"] {
            XCTAssertEqual(VoiceCommand.parse(said), .notCommand, said)
        }
    }

    func testSixWordsAreShortSevenAreNot() {
        XCTAssertEqual(VoiceCommand.parse("Diva one two three four French"), .notUnderstood)
        XCTAssertEqual(VoiceCommand.parse("Diva one two three four five French"), .notCommand)
        XCTAssertEqual(VoiceCommand.parse("Die war one two three French"), .notUnderstood) // wake form counts as one
    }

    func testKeywordIsAWholeLanguageNameFirst() {
        XCTAssertEqual(VoiceCommand.keyword("French, guten Tag")?.language, "fr")
        XCTAssertEqual(VoiceCommand.keyword("French, guten Tag")?.rest, "guten Tag")
        XCTAssertEqual(VoiceCommand.keyword("  german hello")?.language, "de")
        XCTAssertNil(VoiceCommand.keyword("Frenchman is here"))
        XCTAssertNil(VoiceCommand.keyword("I said French"))
    }
}

final class VoiceGateTests: XCTestCase {
    func testCommandOnlyOnTheFirstShownTextAndItsWordsStayOut() {
        var g = VoiceGate(keywordMode: false)
        // too little speech, or blank: held
        XCTAssertTrue(g.filter(confirmed: "", volatile: "Diva, translate", speechHeard: 1).hold)
        XCTAssertTrue(g.filter(confirmed: "", volatile: " ", speechHeard: 2).hold)
        // could still grow: held
        XCTAssertTrue(g.filter(confirmed: "", volatile: "Diva, translate to", speechHeard: 2).hold)
        let r = g.filter(confirmed: "", volatile: "Diva, translate to French and so", speechHeard: 3)
        XCTAssertEqual(r.found, .command(.once, language: "fr"))
        XCTAssertEqual(r.volatile, "and so")
        let later = g.filter(confirmed: "Diva, translate to French and so", volatile: " on", speechHeard: 4)
        XCTAssertNil(later.found)
        XCTAssertEqual(later.confirmed, "and so")
        XCTAssertEqual(later.volatile, " on")
    }

    func testPlainTextPassesAndIsNeverCheckedAgain() {
        var g = VoiceGate(keywordMode: false)
        let r = g.filter(confirmed: "", volatile: "Hello", speechHeard: 2)
        XCTAssertFalse(r.hold)
        XCTAssertNil(r.found)
        XCTAssertNil(g.filter(confirmed: "", volatile: "Diva, translation off", speechHeard: 3).found)
    }

    func testNotUnderstoodKeepsTheWords() {
        var g = VoiceGate(keywordMode: false)
        let r = g.filter(confirmed: "", volatile: "Diva, translate to Klingon", speechHeard: 2)
        XCTAssertEqual(r.found, .notUnderstood)
        XCTAssertEqual(r.volatile, "Diva, translate to Klingon")
        XCTAssertEqual(g.stripped("Diva, translate to Klingon, really"), "Diva, translate to Klingon, really")
    }

    func testKeywordOnlyInKeywordMode() {
        var plain = VoiceGate(keywordMode: false)
        XCTAssertNil(plain.filter(confirmed: "", volatile: "French hello", speechHeard: 2).found)
        var mode = VoiceGate(keywordMode: true)
        let r = mode.filter(confirmed: "", volatile: "French, hello", speechHeard: 2)
        XCTAssertEqual(r.found, .keyword(language: "fr"))
        XCTAssertEqual(r.volatile, "hello")
        XCTAssertEqual(mode.stripped("French, hello there"), "hello there")
    }

    func testRevisedCommandWordsDoNotLeak() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertEqual(g.filter(confirmed: "", volatile: "Diva, translate to French", speechHeard: 2).found, .command(.once, language: "fr"))
        // the recognizer revises the command words (same length): they must not come back as text
        let r = g.filter(confirmed: "", volatile: "Deva, translate to Frenck, hello", speechHeard: 3)
        XCTAssertNil(r.found)
        XCTAssertEqual(r.volatile, "hello")
        XCTAssertEqual(g.stripped("Diva, translate to French. Hello"), "Hello")
        XCTAssertEqual(g.stripped("Diva, translate to French hello"), "hello")
    }

    func testAPartialWakeWordIsHeldAndAShortDictationStaysPlain() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertTrue(g.filter(confirmed: "", volatile: "Di", speechHeard: 2).hold)
        XCTAssertEqual(g.filter(confirmed: "", volatile: "Diva, translation off", speechHeard: 3).found, .command(.off, language: nil))
        var lone = VoiceGate(keywordMode: false)
        XCTAssertNil(lone.finish("Di"))
        XCTAssertEqual(lone.stripped("Di"), "Di")
    }

    func testTheFinalTextDecidesWhenNothingWasChecked() {
        var short = VoiceGate(keywordMode: false)
        XCTAssertEqual(short.finish("Diva, translation off"), .command(.off, language: nil))
        var growing = VoiceGate(keywordMode: false)
        XCTAssertTrue(growing.filter(confirmed: "", volatile: "Diva, translat", speechHeard: 2).hold)
        XCTAssertEqual(growing.finish("Diva, translat"), .notUnderstood)
        XCTAssertEqual(growing.stripped("Diva, translat"), "Diva, translat")
        var done = VoiceGate(keywordMode: false)
        _ = done.filter(confirmed: "", volatile: "Hello", speechHeard: 2)
        XCTAssertNil(done.finish("Hello"))
    }
}

final class TranslationRulesTests: XCTestCase {
    private func ready(modes: [TranslationMode] = [], profiles: [Profile] = []) -> AppState {
        var s = AppState(ownBundleID: "me", profiles: profiles)
        s.model = .ready; s.microphone = .granted; s.inputSourceReady = true; s.accessibility = true
        s.modes = modes
        return s
    }
    private func run(_ s: AppState, _ events: [Event]) -> (AppState, [Effect]) {
        events.reduce((s, [Effect]())) { acc, e in let (n, fx) = reduce(acc.0, e); return (n, acc.1 + fx) }
    }
    private func listening(modes: [TranslationMode] = []) -> AppState {
        run(ready(modes: modes), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)]).0
    }

    func testOnceTranslatesThisDictationOnly() {
        var (s, fx) = run(listening(), [.voiceCommandHeard(.once, language: "fr")])
        XCTAssertEqual(fx, [.tonePlayed(.command)])
        XCTAssertEqual(s.dictation?.translateTo, "fr")
        XCTAssertEqual(s.modes, [])
        s = run(s, [.hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva"), .finalTranslationReady("x")]).0
        XCTAssertNil(run(s, [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)]).0.dictation?.translateTo)
    }

    func testAlwaysSetsTheModeOfThisAppOnlyAndTranslatesFromTheStart() {
        let s = run(listening(), [.voiceCommandHeard(.always, language: "es")]).0
        XCTAssertEqual(s.modes, [TranslationMode(bundleID: "app", target: "es")])
        let (next, fx) = run(ready(modes: s.modes), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)])
        XCTAssertEqual(next.dictation?.translateTo, "es")
        XCTAssertEqual(fx.suffix(3).first, .markedTextShown("ES …", committable: false))
        let other = run(ready(modes: s.modes), [.hotkeyPressed(targetBundleID: "other", activeInputSource: "de"), .fieldChecked(hasTextField: true)]).0
        XCTAssertNil(other.dictation?.translateTo)
        // a second "always" replaces the target
        XCTAssertEqual(run(next, [.voiceCommandHeard(.always, language: "de")]).0.modes, [TranslationMode(bundleID: "app", target: "de")])
    }

    func testKeywordsOnThenTheKeywordTranslatesOneDictation() {
        var s = run(listening(), [.voiceCommandHeard(.keywordsOn, language: nil)]).0
        XCTAssertEqual(s.modes, [TranslationMode(bundleID: "app", target: nil)])
        XCTAssertNil(s.dictation?.translateTo)
        let (next, fx) = run(ready(modes: s.modes), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)])
        XCTAssertEqual(fx.suffix(3).first, .markedTextShown("TR …", committable: false))
        s = run(next, [.translationKeywordHeard(language: "fr")]).0
        XCTAssertEqual(s.dictation?.translateTo, "fr")
        // without keyword mode a keyword event does nothing
        XCTAssertNil(run(listening(), [.translationKeywordHeard(language: "fr")]).0.dictation?.translateTo)
    }

    func testPlaceholderLosesTheTRPrefixAfterTheFirstText() {
        let s = run(listening(modes: [TranslationMode(bundleID: "app", target: nil)]),
                    [.textRecognized(confirmed: "", volatile: "", speechHeard: 2)])
        XCTAssertEqual(s.1, [.markedTextShown("…", committable: false)])
    }

    func testOffRemovesTheModeAndEndsTranslation() {
        let s = run(listening(modes: [TranslationMode(bundleID: "app", target: "fr")]), [.voiceCommandHeard(.off, language: nil)])
        XCTAssertEqual(s.0.modes, [])
        XCTAssertNil(s.0.dictation?.translateTo)
        XCTAssertEqual(s.1, [.tonePlayed(.command)])
    }

    func testNotUnderstoodWarnsAndChangesNothing() {
        let modes = [TranslationMode(bundleID: "app", target: "fr")]
        let (s, fx) = run(listening(modes: modes), [.voiceCommandNotUnderstood])
        XCTAssertEqual(fx, [.tonePlayed(.warning)])
        XCTAssertEqual(s.modes, modes)
    }

    func testRejectedDictationShowsEverythingMarkedAndDropsItAtStop() {
        var s = listening(modes: [TranslationMode(bundleID: "app", target: "fr")])
        s = reduce(s, .voiceCommandNotUnderstood).0
        XCTAssertTrue(s.dictation?.rejected ?? false)
        XCTAssertNil(s.dictation?.translateTo)
        let (n, fx) = reduce(s, .textRecognized(confirmed: "Diva is", volatile: " great", speechHeard: 3))
        XCTAssertEqual(fx, [.markedTextShown("Diva is great", committable: false)])
        XCTAssertEqual(n.dictation?.committed, "")
        // focus leaves: the marked text is not committed
        XCTAssertEqual(reduce(n, .focusLeft).1, [.inputSourceRestored("de"), .recognitionDiscarded, .tonePlayed(.aborted)])
        // stop: removed, source back, key after commit
        var t = ready(profiles: [Profile(bundleID: "app", name: "A", keyAfterCommit: .return)])
        for e: Event in [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true),
                         .voiceCommandNotUnderstood, .hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva")] {
            t = reduce(t, e).0
        }
        let end = reduce(t, .finalTextRecognized(rest: "Diva is great"))
        XCTAssertNil(end.0.dictation)
        XCTAssertEqual(end.1, [.markedTextRemoved, .inputSourceRestored("de"), .keyPressed(.return)])
    }

    func testOnlyRealTextIsCommittableAndTheMarkSaysSo() {
        // the translation is text; its placeholder and a rejected dictation's words are not
        let t = run(listening(), [.voiceCommandHeard(.once, language: "fr")]).0
        XCTAssertEqual(reduce(t, .translationReady("Bonjour")).1, [.markedTextShown("Bonjour")])
        XCTAssertEqual(reduce(t, .translationReady("")).1, [.markedTextShown("FR …", committable: false)])
        XCTAssertEqual(reduce(listening(), .textRecognized(confirmed: "", volatile: " hi", speechHeard: 2)).1, [.markedTextShown(" hi")])
    }

    func testRejectionAlsoCountsAtStop() {
        let s = run(listening(), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva"), .voiceCommandNotUnderstood])
        XCTAssertEqual(s.1.suffix(1), [.tonePlayed(.warning)])
        XCTAssertEqual(reduce(s.0, .finalTextRecognized(rest: "Diva, trans")).1, [.markedTextRemoved, .inputSourceRestored("de")])
    }

    func testNoCommandAfterCommittedText() {
        var s = listening()
        s.dictation?.committed = "x"
        XCTAssertEqual(run(s, [.voiceCommandHeard(.once, language: "fr")]).1, [])
    }

    func testCommandsAlsoCountAtStopForADictationTooShortToBeChecked() {
        let s = run(listening(), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva"),
                                   .voiceCommandHeard(.always, language: "fr")])
        XCTAssertEqual(s.0.dictation?.translateTo, "fr")
        XCTAssertEqual(s.0.modes.count, 1)
    }

    func testTranslatingCommitsNothingAndRequestsTranslation() {
        let s = run(listening(), [.voiceCommandHeard(.once, language: "fr")]).0
        let (n, fx) = reduce(s, .textRecognized(confirmed: "guten Tag", volatile: " zusammen", speechHeard: 3))
        XCTAssertEqual(fx, [.translationRequested(target: "fr", confirmed: "guten Tag", volatile: " zusammen")])
        XCTAssertEqual(n.dictation?.committed, "")
    }

    func testTranslationReplacesTheMarkedTextAndEmptyShowsTheModePlaceholder() {
        let s = run(listening(), [.voiceCommandHeard(.once, language: "fr")]).0
        var (n, fx) = reduce(s, .translationReady("Bonjour"))
        XCTAssertEqual(fx, [.markedTextShown("Bonjour")])
        (n, fx) = reduce(n, .translationReady(""))
        XCTAssertEqual(fx, [.markedTextShown("FR …", committable: false)])
        XCTAssertEqual(n.dictation?.marked, "…")
        XCTAssertEqual(reduce(listening(), .translationReady("x")).1, [])
    }

    func testFailureWarnsAndGoesOnUntranslatedButKeepsTheMode() {
        let s = run(listening(modes: [TranslationMode(bundleID: "app", target: "fr")]), [.hotkeyPressed(targetBundleID: "app", activeInputSource: "x")]).0
        _ = s
        var t = listening(modes: [TranslationMode(bundleID: "app", target: "fr")])
        let (n, fx) = reduce(t, .translationFailed("French not installed"))
        XCTAssertEqual(fx, [.tonePlayed(.warning)])
        XCTAssertNil(n.dictation?.translateTo)
        XCTAssertEqual(n.modes.count, 1)
        XCTAssertEqual(reduce(n, .translationFailed("again")).1, [])
        t = n
        XCTAssertEqual(reduce(t, .textRecognized(confirmed: "a", volatile: " b", speechHeard: 3)).1,
                       [.textCommittedIntoField("a"), .markedTextShown(" b")])
    }

    func testStopThenFinalTranslationCommitsAndEnds() {
        var s = ready(profiles: [Profile(bundleID: "app", name: "A", keyAfterCommit: .return)])
        for e: Event in [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true),
                         .voiceCommandHeard(.once, language: "fr"), .hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva")] {
            s = reduce(s, e).0
        }
        XCTAssertEqual(s.dictation?.status, .committing)
        XCTAssertNotNil(reduce(s, .finalTextRecognized(rest: "x")).0.dictation)
        let (n, fx) = reduce(s, .finalTranslationReady("Bonjour tout le monde"))
        XCTAssertNil(n.dictation)
        XCTAssertEqual(fx, [.textCommittedIntoField("Bonjour tout le monde"), .inputSourceRestored("de"), .keyPressed(.return), .tonePlayed(.end)])
    }

    func testFailureWhileCommittingFallsBackToPlainCommit() {
        var s = run(listening(), [.voiceCommandHeard(.once, language: "fr"), .hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva")]).0
        let (n, fx) = reduce(s, .translationFailed("x"))
        XCTAssertEqual(fx, [.tonePlayed(.warning)])
        s = n
        XCTAssertEqual(reduce(s, .finalTextRecognized(rest: "guten Tag")).1,
                       [.textCommittedIntoField("guten Tag"), .inputSourceRestored("de"), .tonePlayed(.end)])
    }

    func testFocusLeavingWhileTranslatingCommitsTheTranslationShown() {
        var s = run(listening(), [.voiceCommandHeard(.once, language: "fr")]).0
        s = reduce(s, .translationReady("Bonjour")).0
        XCTAssertEqual(reduce(s, .focusLeft).1, [.textCommittedIntoField("Bonjour"), .inputSourceRestored("de"), .recognitionDiscarded, .tonePlayed(.aborted)])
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

final class GermanOnOffTests: XCTestCase {
    func testAGermanWordStillBeingSpokenCouldGrowIntoOnOrOff() {
        XCTAssertEqual(VoiceCommand.parse("Diva, translation a"), .incomplete)
        XCTAssertEqual(VoiceCommand.parse("Diva, translation au"), .incomplete)
        XCTAssertEqual(VoiceCommand.parse("Diva, turn a"), .incomplete)
    }
}

final class CommandResidueTests: XCTestCase {
    /// 30 Nov 15:17:47: the command matched on "Diva translation aus"; the
    /// final text was "Diva, translation aus." (a comma more) and the cut by
    /// characters left "s.".
    func testAFinalTextThatPunctuatesTheCommandDifferentlyLeavesNothing() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertEqual(g.filter(confirmed: "", volatile: "Diva translation aus", speechHeard: 3).found, .command(.off, language: nil))
        XCTAssertEqual(g.stripped("Diva, translation aus."), "")
        XCTAssertEqual(g.stripped("Diva, translation aus. Hello"), "Hello")
    }

    func testARevisedTextThatNoLongerParsesStillGetsTheEarlierWordsCut() {
        var g = VoiceGate(keywordMode: false)
        _ = g.filter(confirmed: "", volatile: "Diva translate to French", speechHeard: 3)
        // "Diva" revised to a word that is no wake word: the characters first taken are cut
        XCTAssertEqual(g.stripped("Dova translate to French hello"), "hello")
        XCTAssertEqual(g.stripped("Diva translate to French hello"), "hello")
    }
}

final class CommandOnlyToneTests: XCTestCase {
    private func stop(_ commands: [Event], final: Event, modes: [TranslationMode] = []) -> [Effect] {
        var s = AppState(ownBundleID: "diva")
        s.model = .ready; s.microphone = .granted; s.inputSourceReady = true; s.accessibility = true
        s.modes = modes
        var fx: [Effect] = []
        for e: Event in [.hotkeyPressed(targetBundleID: "app", activeInputSource: "de"), .fieldChecked(hasTextField: true)] + commands
            + [.hotkeyPressed(targetBundleID: "app", activeInputSource: "Diva"), final] {
            (s, fx) = reduce(s, e)
        }
        return fx
    }

    func testADictationThatWasOnlyACommandPlaysNoEndTone() {
        XCTAssertFalse(stop([.voiceCommandHeard(.off, language: nil)], final: .finalTextRecognized(rest: "")).contains(.tonePlayed(.end)))
        XCTAssertFalse(stop([.voiceCommandHeard(.always, language: "fr")], final: .finalTranslationReady("")).contains(.tonePlayed(.end)))
    }

    func testACommandWithTextAfterItStillPlaysTheEndTone() {
        XCTAssertTrue(stop([.voiceCommandHeard(.off, language: nil)], final: .finalTextRecognized(rest: "hello")).contains(.tonePlayed(.end)))
        XCTAssertTrue(stop([], final: .finalTextRecognized(rest: "")).contains(.tonePlayed(.end)))
    }
}

final class TranslatedWordTests: XCTestCase {
    /// 30 Nov 15:29:54: "Diva always translated to French" landed as plain text.
    func testTranslatedCountsAsTranslate() {
        XCTAssertEqual(VoiceCommand.parse("Diva, always translated to French"), .command(.always, language: "fr", rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva, translated to French"), .command(.once, language: "fr", rest: ""))
    }
}

/// The recordings of 30 Nov 16:38–16:49 (spec 0.4.7).
final class SplitWakeWordTests: XCTestCase {
    func testTheKeptRecordingsAreCommands() {
        XCTAssertEqual(VoiceCommand.parse("Diva Stopped Translating."), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Die Word Translation aus."), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Die war Translation aus."), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva Translation aus."), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva Translation of."), .command(.off, language: nil, rest: "")) // 14:20:53
    }

    func testAGermanSentenceWithTheSameStartStaysText() {
        for said in ["Die war schön.", "Die war in Berlin", "Die Selection blieb da.", "Die war"] {
            let r = VoiceCommand.parse(said)
            XCTAssertTrue(r == .notCommand || r == .growingWake, "\(said): \(r)")
        }
    }

    func testTheStartOfASplitFormKeepsGrowing() {
        for said in ["Die", "Die wa", "Die war translat", "Die Word translation a"] {
            let r = VoiceCommand.parse(said)
            XCTAssertTrue(r == .growingWake || r == .incomplete, "\(said): \(r)")
        }
    }

    func testAGateStripsASplitWakeWordAndStoppedCommand() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertEqual(g.filter(confirmed: "", volatile: "Die war Translation aus.", speechHeard: 3).found, .command(.off, language: nil))
        XCTAssertEqual(g.stripped("Die war Translation aus. Hallo"), "Hallo")
    }
}

/// Every verb of a command also counts in its "-ed" form (spec 0.4.8).
final class PastTenseVerbTests: XCTestCase {
    func testEveryVerbCountsInItsEdForm() {
        XCTAssertEqual(VoiceCommand.parse("Diva switched to French"), .command(.always, language: "fr", rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva turned translation off"), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva turned off translation"), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva kept translating to French"), .command(.always, language: "fr", rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva started translation"), .command(.keywordsOn, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva enabled translation"), .command(.keywordsOn, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva disabled translation"), .command(.off, language: nil, rest: ""))
        XCTAssertEqual(VoiceCommand.parse("Diva stopped translation"), .command(.off, language: nil, rest: ""))
    }

    func testAPastFormStillGrows() {
        for said in ["Diva switche", "Diva turne", "Diva stopp"] {
            let r = VoiceCommand.parse(said)
            XCTAssertTrue(r == .incomplete || r == .growingWake, "\(said): \(r)")
        }
    }
}

final class WakeFormTextTests: XCTestCase {
    func testAnOrdinaryTextWithAWakeFormIsKeptWhole() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertNil(g.filter(confirmed: "", volatile: "Die war gut gestern Abend.", speechHeard: 3).found)
        XCTAssertNil(g.finish("Die war gut gestern Abend."))
        XCTAssertEqual(g.stripped("Die war gut gestern Abend."), "Die war gut gestern Abend.")
    }

    func testAShortHalfCommandAtStopIsOrdinaryTextWithoutACoreWord() {
        var g = VoiceGate(keywordMode: false)
        XCTAssertTrue(g.filter(confirmed: "", volatile: "Diver turn", speechHeard: 2).hold)
        XCTAssertNil(g.finish("Diver turn"))
    }
}

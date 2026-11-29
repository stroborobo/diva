import XCTest
@testable import DivaCore

final class RulesTests: XCTestCase {
    private func ready(profiles: [Profile] = []) -> AppState {
        var s = AppState(ownBundleID: "de.stroborobo.Diva", profiles: profiles)
        s.model = .ready; s.microphone = .granted; s.accessibility = true; s.inputSourceReady = true
        return s
    }
    private let wow = Profile(bundleID: "wow", name: "WoW", keyBeforeStart: .f13,
                              keyAfterCommit: .return, language: "en")
    private func run(_ s: AppState, _ events: [Event]) -> (AppState, [Effect]) {
        events.reduce((s, [Effect]())) { acc, e in
            let (n, fx) = reduce(acc.0, e); return (n, acc.1 + fx)
        }
    }
    private func listening(_ p: [Profile] = []) -> AppState {
        run(ready(profiles: p), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "de"),
                                 .fieldChecked(hasTextField: true)]).0
    }

    func testStartPressesTheKeyBeforeThenChecksField() {
        let (s, fx) = run(ready(profiles: [wow]), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "de")])
        XCTAssertEqual(s.dictation?.status, .starting)
        XCTAssertEqual(fx, [.keyPressed(.f13), .inputSourceSwitchedToDiva, .fieldCheckRequested(after: .milliseconds(150))])
    }

    func testReactivationIsRequestedBeforeTheFieldCheckUnlessNever() {
        for mode in Reactivation.allCases {
            var p = wow; p.keyBeforeStart = .none; p.reactivateAfterSwitch = mode
            let fx = run(ready(profiles: [p]), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "de")]).1
            let reactivation: [Effect] = mode == .never ? [] : [.appReactivationRequested(bundleID: "wow", mode)]
            XCTAssertEqual(fx, [.inputSourceSwitchedToDiva] + reactivation + [.fieldCheckRequested(after: .milliseconds(150))])
        }
        // without a profile, no reactivation
        let fx = run(ready(), [.hotkeyPressed(targetBundleID: "other", activeInputSource: "de")]).1
        XCTAssertEqual(fx, [.inputSourceSwitchedToDiva, .fieldCheckRequested(after: .milliseconds(150))])
    }

    func testFieldFoundSwitchesAndListens() {
        let (s, fx) = run(ready(profiles: [wow]), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "de"),
                                                   .fieldChecked(hasTextField: true)])
        XCTAssertEqual(s.dictation?.status, .listening)
        XCTAssertEqual(fx.suffix(3), [.markedTextShown("…", committable: false), .listeningStarted(language: "en"), .tonePlayed(.start)])
        XCTAssertEqual(s.dictation?.marked, "…")
    }

    func testNoFieldRefusesWithoutReturnAfter() {
        let (s, fx) = run(ready(profiles: [wow]), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "de"),
                                                   .fieldChecked(hasTextField: false)])
        XCTAssertNil(s.dictation)
        XCTAssertEqual(fx.suffix(3), [.inputSourceRestored("de"), .tonePlayed(.warning), .dictationRefused(.noTextField)])
        XCTAssertEqual(fx.filter { if case .keyPressed = $0 { true } else { false } }, [.keyPressed(.f13)])
    }

    func testRefusalReasonsInOrder() {
        var s = ready(); s.model = .loading
        XCTAssertEqual(run(s, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).1,
                       [.tonePlayed(.warning), .dictationRefused(.modelNotReady)])
        s = ready(); s.microphone = .undecided
        XCTAssertEqual(run(s, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).1.last,
                       .dictationRefused(.noMicrophone))
        s = ready(); s.inputSourceReady = false
        XCTAssertEqual(run(s, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).1.last,
                       .dictationRefused(.noInputSource))
    }

    func testAccessibilityOnlyNeededForProfilesThatPressAKey() {
        var s = ready(profiles: [wow, Profile(bundleID: "plain", name: "P"),
                                 Profile(bundleID: "after", name: "A", keyAfterCommit: .f20)])
        s.accessibility = false
        XCTAssertEqual(run(s, [.hotkeyPressed(targetBundleID: "after", activeInputSource: "x")]).1.last,
                       .dictationRefused(.noAccessibility))
        XCTAssertEqual(run(s, [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "x")]).1.last,
                       .dictationRefused(.noAccessibility))
        XCTAssertNotNil(run(s, [.hotkeyPressed(targetBundleID: "plain", activeInputSource: "x")]).0.dictation)
        XCTAssertNotNil(run(s, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).0.dictation)
    }

    func testConfirmedCommitsOnlyNewPartAndMarkedFollows() {
        var (s, fx) = run(listening(), [.textRecognized(confirmed: "Hello", volatile: " wor", speechHeard: 2)])
        XCTAssertEqual(fx, [.textCommittedIntoField("Hello"), .markedTextShown(" wor")])
        (s, fx) = run(s, [.textRecognized(confirmed: "Hello world", volatile: " x", speechHeard: 3)])
        XCTAssertEqual(fx, [.textCommittedIntoField(" world"), .markedTextShown(" x")])
        XCTAssertEqual(s.dictation?.committed, "Hello world")
    }

    func testRecognitionsBeforeFirstTextAfterAreIgnored() {
        let (s, fx) = run(listening(), [.textRecognized(confirmed: "", volatile: "Yeah.", speechHeard: 1.4)])
        XCTAssertTrue(fx.isEmpty); XCTAssertEqual(s.dictation?.marked, "…")
    }

    func testPlaceholderShowsAgainWhenEverythingIsCommitted() {
        let (s, fx) = run(listening(), [.textRecognized(confirmed: "Hello", volatile: "", speechHeard: 9)])
        XCTAssertEqual(fx, [.textCommittedIntoField("Hello"), .markedTextShown("…", committable: false)])
        // never committed: a focus change commits nothing more
        XCTAssertEqual(run(s, [.focusLeft]).1, [.inputSourceRestored("de"), .recognitionDiscarded, .tonePlayed(.aborted)])
    }

    func testFocusLeftBeforeFirstTextCommitsNothing() {
        let (_, fx) = run(listening(), [.focusLeft])
        XCTAssertEqual(fx, [.inputSourceRestored("de"), .recognitionDiscarded, .tonePlayed(.aborted)])
    }

    func testOpenInputSourceSettingsOnlyWhileMissing() {
        var s = ready(); s.inputSourceReady = false
        XCTAssertEqual(run(s, [.openInputSourceSettings]).1, [.systemSettingsOpened(.keyboard)])
        XCTAssertTrue(run(ready(), [.openInputSourceSettings]).1.isEmpty)
    }

    func testInputSourceChecked() {
        let s = run(ready(), [.inputSourceChecked(ready: false, failure: "x")]).0
        XCTAssertFalse(s.inputSourceReady); XCTAssertEqual(s.inputSourceFailure, "x")
    }

    func testNonExtendingConfirmedCommitsNothing() {
        let s = run(listening(), [.textRecognized(confirmed: "Hello", volatile: "", speechHeard: 2)]).0
        let (n, fx) = run(s, [.textRecognized(confirmed: "Jelly", volatile: "v", speechHeard: 2)])
        XCTAssertEqual(fx, [.markedTextShown("v")])
        XCTAssertEqual(n.dictation?.committed, "Hello")
    }

    func testStopThenCommitOrderAndReturnEvenIfEmpty() {
        let s = listening([wow])
        let (n, fx) = run(s, [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "x")])
        XCTAssertEqual(fx, [.finalRecognitionRequested])
        let (e, fx2) = run(n, [.finalTextRecognized(rest: "")])
        XCTAssertEqual(fx2, [.textCommittedIntoField(""), .inputSourceRestored("de"), .keyPressed(.return), .tonePlayed(.end)])
        XCTAssertNil(e.dictation)
    }

    func testHotkeyIgnoredWhileStartingAndCommitting() {
        let starting = run(ready(), [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).0
        XCTAssertTrue(run(starting, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).1.isEmpty)
        let committing = run(listening(), [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).0
        XCTAssertTrue(run(committing, [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x")]).1.isEmpty)
    }

    func testFocusLeftCommitsMarkedRestoresNoReturn() {
        let s = run(listening([wow]), [.textRecognized(confirmed: "", volatile: "abc", speechHeard: 2)]).0
        let (n, fx) = run(s, [.focusLeft])
        XCTAssertEqual(fx, [.textCommittedIntoField("abc"), .inputSourceRestored("de"), .recognitionDiscarded, .tonePlayed(.aborted)])
        XCTAssertNil(n.dictation)
    }

    func testQuitWhileListeningWaitsForCommit() {
        let (s, fx) = run(listening(), [.quit])
        XCTAssertEqual(fx, [.finalRecognitionRequested])
        XCTAssertTrue(s.quitting)
        XCTAssertEqual(run(s, [.finalTextRecognized(rest: "x")]).1.last, .quit)
    }

    func testQuitWhileStartingDropsOnFieldCheck() {
        let s = run(ready(), [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x"), .quit]).0
        let (n, fx) = run(s, [.fieldChecked(hasTextField: true)])
        XCTAssertEqual(fx, [.inputSourceRestored("x"), .quit]); XCTAssertNil(n.dictation)
    }

    func testFocusLeftWhileQuittingQuitsAfterRestoringTheSource() {
        let (s, _) = run(listening(), [.quit])
        // committing: the focus loss is ignored, the commit decides
        XCTAssertTrue(run(s, [.focusLeft]).1.isEmpty)
        let (n, fx) = run(run(listening(), [.textRecognized(confirmed: "", volatile: "abc", speechHeard: 2)]).0, [.quit])
        XCTAssertEqual(fx, [.finalRecognitionRequested])
        XCTAssertEqual(run(n, [.finalTextRecognized(rest: "abc")]).1,
                       [.textCommittedIntoField("abc"), .inputSourceRestored("de"), .tonePlayed(.end), .quit])
    }

    func testFocusLeftWhileListeningAndQuittingNeverStartsADictationAgain() {
        // quit pressed while starting, then the field never shows: no dictation, quit once
        let s = run(ready(), [.hotkeyPressed(targetBundleID: nil, activeInputSource: "x"), .quit]).0
        let (n, fx) = run(s, [.focusLeft])
        XCTAssertEqual(fx, [.inputSourceRestored("x"), .recognitionDiscarded, .quit])
        XCTAssertNil(n.dictation)
    }

    func testNoKeyIsPressedAfterTheCommitWhenTheProfileHasNone() {
        var p = wow; p.keyAfterCommit = .none
        let s = run(listening([p]), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "x")]).0
        XCTAssertEqual(run(s, [.finalTextRecognized(rest: "x")]).1, [.textCommittedIntoField("x"), .inputSourceRestored("de"), .tonePlayed(.end)])
        // and none without a profile at all
        let t = run(listening(), [.hotkeyPressed(targetBundleID: "wow", activeInputSource: "x")]).0
        XCTAssertEqual(run(t, [.finalTextRecognized(rest: "")]).1, [.textCommittedIntoField(""), .inputSourceRestored("de"), .tonePlayed(.end)])
    }

    func testFinalRestIsWhatTheFinalTextAddsToTheCommittedText() {
        XCTAssertEqual(finalRest(final: "Hello there", committed: "Hello"), " there")
        XCTAssertEqual(finalRest(final: "Hello", committed: "Hello"), "")
        XCTAssertEqual(finalRest(final: "Hello", committed: ""), "Hello")
    }

    func testFinalRestIsEmptyWhenTheFinalTextDoesNotExtendTheCommittedText() {
        XCTAssertEqual(finalRest(final: "Jelly there", committed: "Hello"), "")
        XCTAssertEqual(finalRest(final: "He", committed: "Hello"), "")
    }

    func testQuitIdle() { XCTAssertEqual(run(ready(), [.quit]).1, [.quit]) }

    func testAppStartOpensSettingsWhenSomethingMissing() {
        let (s, fx) = reduce(AppState(ownBundleID: "x"), .appStarted(modelOnDisk: false, microphone: .undecided,
                             accessibility: false, inputSourceReady: true, inputSourceFailure: nil))
        XCTAssertEqual(s.model, .missing); XCTAssertEqual(fx, [.settingsShown])
        let (t, fx2) = reduce(AppState(ownBundleID: "x"), .appStarted(modelOnDisk: true, microphone: .granted,
                             accessibility: true, inputSourceReady: true, inputSourceFailure: nil))
        XCTAssertEqual(t.model, .loading); XCTAssertEqual(fx2, [.modelLoadRequested])
    }

    func testModelRetryAndDownload() {
        var s = AppState(ownBundleID: "x")
        XCTAssertEqual(run(s, [.downloadModel]).1, [.modelLoadRequested])
        s.model = .failed("net")
        XCTAssertEqual(run(s, [.retryModel]).1, [.modelLoadRequested])
        XCTAssertTrue(run(s, [.downloadModel]).1.isEmpty)
    }

    func testProfiles() {
        var s = AppState(ownBundleID: "me")
        s = run(s, [.addProfile(bundleID: "me", name: "Diva"), .addProfile(bundleID: "a", name: "A"),
                    .addProfile(bundleID: "a", name: "A2")]).0
        XCTAssertEqual(s.profiles.map(\.bundleID), ["a"])
        XCTAssertEqual([s.profiles[0].keyBeforeStart, s.profiles[0].keyAfterCommit], [.none, .none])
        s = run(s, [.changeProfile(bundleID: "a", keyBeforeStart: .escape, keyAfterCommit: .f17,
                                  reactivateAfterSwitch: .whenNoField, language: "de")]).0
        XCTAssertEqual(s.profiles[0].language, "de")
        XCTAssertEqual(s.profiles[0].keyBeforeStart, .escape)
        XCTAssertEqual(s.profiles[0].keyAfterCommit, .f17)
        XCTAssertEqual(s.profiles[0].reactivateAfterSwitch, .whenNoField)
        XCTAssertTrue(run(s, [.removeProfile(bundleID: "a")]).0.profiles.isEmpty)
    }
}

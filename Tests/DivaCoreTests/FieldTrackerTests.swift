import XCTest
@testable import DivaCore

final class FieldTrackerTests: XCTestCase {
    func testAClientAttachedBeforeAndDetachedSinceIsNoField() {
        var t = FieldTracker()
        t.activate(1, app: "claude", at: 0)
        t.deactivate(1)
        t.begin()
        XCTAssertNil(t.fieldApp) // a client that detached before the dictation does not count
    }

    func testAClientStillAttachedAtBeginCounts() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0)
        t.begin()
        XCTAssertEqual(t.fieldApp, "textedit")
    }

    func testAToggleAfterBeginCountsAsTheField() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 1.0)
        t.deactivate(2)
        XCTAssertEqual(t.fieldApp, "wow")
    }

    func testEndForgetsTheField() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 1.0)
        t.deactivate(2)
        t.end()
        t.begin()
        XCTAssertNil(t.fieldApp)
        XCTAssertNil(t.target)
    }

    func testEndForgetsDetachedClientsButKeepsTheAttachedOne() {
        var t = FieldTracker()
        t.activate(1, app: "claude", at: 0)
        t.activate(2, app: "wow", at: 1)
        t.deactivate(1)
        t.begin()
        t.end()
        // the attached client is still the field of the next dictation
        t.begin()
        XCTAssertEqual(t.fieldApp, "wow")
        XCTAssertTrue(t.isAttached(2))
        XCTAssertFalse(t.isAttached(1))
        // a detached client does not come back as a field
        t.end()
        t.deactivate(2)
        t.begin()
        XCTAssertNil(t.fieldApp)
    }

    func testAnActivateAndDeactivatePairIsNoFocusLoss() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 0.5)
        t.activate(2, app: "wow", at: 10.000)
        t.deactivate(2)
        XCTAssertFalse(t.isFocusLoss(2, at: 10.002))
        // also when the activate comes right after the deactivate
        XCTAssertFalse(t.isFocusLoss(2, at: 9.9))
    }

    func testADeactivateWithoutActivateNearbyIsAFocusLoss() {
        var t = FieldTracker()
        t.begin()
        t.activate(2, app: "wow", at: 0.5)
        t.deactivate(2)
        XCTAssertTrue(t.isFocusLoss(2, at: 3.0))
    }

    func testAnotherFieldInTheSameAppIsAFocusLossAndKeepsTheTarget() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0.5)
        t.begin()
        t.deactivate(1)
        t.activate(3, app: "textedit", at: 2.01) // a new client: another field
        XCTAssertTrue(t.isFocusLoss(1, at: 2.0))
        XCTAssertEqual(t.target, 1) // the text so far goes into the first field
    }

    func testNoFocusLossOutsideADictation() {
        var t = FieldTracker()
        t.activate(1, app: "textedit", at: 0.5)
        t.deactivate(1)
        XCTAssertFalse(t.isFocusLoss(1, at: 5))
    }
}

/// The IME events of Diva.log, 19 Nov 17:40:35–17:40:48: a dictation in WoW,
/// then the user switched to the Claude app. WoW never deactivated its client; the
/// Claude app's client attaching was the only sign. The checks run as the
/// input method runs them, `toggleWindow + 0.01` after each event.
final class FieldTrackerReplayTests: XCTestCase {
    enum Event { case attach(Int, String), detach(Int), commitAsked(Int) }
    static let wow = 1, claude = 2

    /// Returns the time of the event that ended the dictation, nil if none.
    func replay(_ events: [(Double, Event)], begin: Double) -> Double? {
        var t = FieldTracker()
        var checks: [(due: Double, at: Double, check: (FieldTracker) -> Bool)] = []
        var begun = false
        for (time, event) in events {
            for c in checks where c.due <= time && c.check(t) { return c.at }
            checks.removeAll { $0.due <= time }
            if !begun, time >= begin { t.begin(); begun = true }
            let due = time + FieldTracker.toggleWindow + 0.01
            switch event {
            case let .attach(id, app):
                t.activate(id, app: app, at: time)
                if begun, let target = t.target, target != id {
                    checks.append((due, time, { $0.isTakenOver(by: id) }))
                }
            case let .detach(id):
                t.deactivate(id)
                if begun { checks.append((due, time, { $0.target == id && $0.isFocusLoss(id, at: time) })) }
            case .commitAsked:
                break // not a focus loss in itself (the input method only logs it)
            }
        }
        return checks.first { $0.check(t) }?.at
    }

    let log: [(Double, Event)] = [
        (35.000, .attach(wow, "com.blizzard.worldofwarcraft")), // attached before ⇧F12
        (35.743, .detach(wow)), (35.744, .attach(wow, "com.blizzard.worldofwarcraft")),
        (35.746, .commitAsked(wow)), (35.746, .detach(wow)),
        (35.761, .attach(wow, "com.blizzard.worldofwarcraft")),
        (37.787, .attach(claude, "com.anthropic.claudefordesktop")),
        (38.736, .detach(wow)), (38.738, .attach(wow, "com.blizzard.worldofwarcraft")),
        (38.739, .commitAsked(wow)), (38.740, .detach(wow)),
        (38.740, .attach(wow, "com.blizzard.worldofwarcraft")),
        (38.741, .commitAsked(wow)), (38.742, .detach(wow)),
        (47.244, .detach(claude)), (47.246, .attach(claude, "com.anthropic.claudefordesktop")),
    ]

    func testTheClaudeAppTakingTheFocusFromWoWEndsTheDictation() {
        XCTAssertEqual(replay(log, begin: 35.708), 37.787)
    }

    /// 18:27:11: no reactivation (WoW's field attached at begin); WoW asks to
    /// commit 12 ms after begin, when its chat opens, and stays attached.
    func testWoWsCommitRequestWhenItsChatOpensEndsNothing() {
        let events: [(Double, Event)] = [
            (10.000, .attach(Self.wow, "com.blizzard.worldofwarcraft")),
            (11.810, .commitAsked(Self.wow)),
            (14.000, .commitAsked(Self.wow)),
        ]
        XCTAssertNil(replay(events, begin: 11.798))
    }

    /// 18:27:00: no field at begin, so Diva reactivates; its own settings
    /// window's field attaches while Diva is in front, then detaches later.
    func testDivasOwnFieldDuringTheReactivationIsNeitherTheFieldNorAFocusLoss() {
        let diva = 3
        let events: [(Double, Event)] = [
            (0.309, .attach(diva, "de.stroborobo.Diva")),
            (0.312, .attach(Self.wow, "com.blizzard.worldofwarcraft")),
            (0.316, .commitAsked(Self.wow)),
            (0.336, .detach(Self.wow)),
            (0.344, .attach(Self.wow, "com.blizzard.worldofwarcraft")),
            (0.587, .detach(diva)),
            (2.000, .commitAsked(Self.wow)),
        ]
        XCTAssertNil(replay(events, begin: 0.252))
        var t = FieldTracker()
        t.begin()
        t.activate(diva, app: "de.stroborobo.Diva", at: 0.309)
        XCTAssertNil(t.fieldApp)
        t.activate(Self.wow, app: "com.blizzard.worldofwarcraft", at: 0.312)
        XCTAssertEqual(t.fieldApp, "com.blizzard.worldofwarcraft")
    }

    func testWoWsOwnTogglesAndTheReactivateStepEndNothing() {
        XCTAssertNil(replay(Array(log.prefix(6)) + [(40.0, .detach(Self.claude))], begin: 35.708))
    }

    /// 30 Nov 14:26:47, a dictation in the Claude app, then a click into Finder:
    /// the Claude app's client bounced (detach, attach, detach) 48 ms before
    /// Finder's field attached, so its last activate was within toggleWindow.
    func testAClientBounceRightBeforeAnotherAppsFieldStillEndsTheDictation() {
        let finder = 3
        let events: [(Double, Event)] = [
            (30.000, .attach(Self.claude, "com.anthropic.claudefordesktop")),
            (47.779, .detach(Self.claude)), (47.780, .attach(Self.claude, "com.anthropic.claudefordesktop")),
            (47.781, .commitAsked(Self.claude)), (47.782, .detach(Self.claude)),
            (47.827, .attach(finder, "com.apple.finder")),
            (51.478, .attach(Self.claude, "com.anthropic.claudefordesktop")), (51.479, .detach(finder)),
        ]
        XCTAssertEqual(replay(events, begin: 40.8), 47.827)
    }

    /// The user comes back at once: the dictation's client attaches again
    /// after the other one, so nothing was taken.
    func testTheDictationsClientAttachingAgainAfterTheOtherOneEndsNothing() {
        let finder = 3
        let events: [(Double, Event)] = [
            (30.000, .attach(Self.claude, "com.anthropic.claudefordesktop")),
            (47.779, .detach(Self.claude)), (47.800, .attach(finder, "com.apple.finder")),
            (47.810, .detach(finder)), (47.820, .attach(Self.claude, "com.anthropic.claudefordesktop")),
        ]
        XCTAssertNil(replay(events, begin: 40.8))
    }
}

/// 30 Nov 14:42:25: the Claude app asked to commit and detached at once,
/// Finder attached 39 ms later, the app committed 206 ms after the request;
/// Electron had dropped the marked text by then.
final class EarlyCommitTests: XCTestCase {
    func testTheMarkedTextGoesInAtTheRequestAndTheFocusLossCommitAddsNothing() {
        var e = EarlyCommit()
        let marked = "Das ist ein Test"
        XCTAssertEqual(e.request(marked: marked), marked) // 25.423: inserted now
        XCTAssertEqual(e.remainder(of: marked), "")       // 25.629: the app commits the same marked text
    }

    func testABounceThatKeepsDictatingDoesNotInsertTheTextTwice() {
        var e = EarlyCommit()
        XCTAssertEqual(e.request(marked: "Das ist"), "Das ist")
        XCTAssertEqual(e.shown("Das ist ein"), " ein")      // the next mark
        XCTAssertEqual(e.remainder(of: "Das ist ein Test"), " ein Test") // the final commit
        XCTAssertEqual(e.remainder(of: "later"), "later")   // nothing is held back after that
    }

    /// Review finding: "foo bar" inserted at the request, then only "foo" confirmed
    /// mid-dictation, then a mark of "bar", then the stop. No word twice, none lost.
    func testAConfirmedStartOfTheInsertedTextAddsNothingAndTheRestStaysShownOnce() {
        var e = EarlyCommit()
        var field = ""
        field += e.request(marked: "foo bar") ?? ""            // the client's request
        field += e.remainder(of: "foo")                        // textCommittedIntoField: "foo"
        XCTAssertEqual(field, "foo bar")
        XCTAssertEqual(e.shown("bar"), "")                     // the next mark shows nothing again
        XCTAssertEqual(e.shown("bar baz"), " baz")             // more speech is added after it
        field += e.remainder(of: "bar baz")                    // the stop
        XCTAssertEqual(field, "foo bar baz")
    }

    func testEveryConfirmInTurnAndThenTheStopAddsOnlyWhatGoesBeyond() {
        var e = EarlyCommit()
        var field = e.request(marked: "a b c") ?? ""
        field += e.remainder(of: "a")
        field += e.remainder(of: "b")
        XCTAssertEqual(field, "a b c")
        field += e.remainder(of: "c d")                        // beyond the insertion: " d" only
        XCTAssertEqual(field, "a b c d")
        XCTAssertEqual(e.remainder(of: "e"), "e")              // nothing is held back after that
    }

    func testASecondRequestInsertsOnlyWhatIsNew() {
        var e = EarlyCommit()
        XCTAssertEqual(e.request(marked: "Das ist"), "Das ist")
        XCTAssertNil(e.request(marked: "Das ist"))
        XCTAssertEqual(e.request(marked: "Das ist ein"), " ein")
    }

    func testNothingMarkedInsertsNothing() {
        var e = EarlyCommit()
        XCTAssertNil(e.request(marked: ""))
        XCTAssertEqual(e.remainder(of: "text"), "text")
    }

    func testRevisedTextIsInsertedWhole() {
        var e = EarlyCommit()
        _ = e.request(marked: "Das ist")
        XCTAssertEqual(e.remainder(of: "Dass ist"), "Dass ist")
    }
}

final class FrontmostTests: XCTestCase {
    static let claude = "com.anthropic.claudefordesktop", safari = "com.apple.Safari"

    /// 30 Nov 15:15:56.186: Safari's client attached, then the Claude app's
    /// again within the same millisecond, so the attach order showed nothing;
    /// the dictation ran on and was lost. The front app shows it.
    func testAnotherAppInFrontEndsTheDictationWhateverTheClientsDid() {
        var t = FieldTracker()
        t.activate(1, app: Self.claude, at: 0)
        t.begin(frontmost: Self.claude)
        t.deactivate(1)
        t.activate(2, app: Self.safari, at: 56.187)
        t.activate(1, app: Self.claude, at: 56.187)
        t.deactivate(1)
        XCTAssertFalse(t.isTakenOver(by: 2)) // the 0.4.3 rule: no answer
        XCTAssertTrue(t.isLeftBehind(frontmost: Self.safari))
    }

    func testTheSameAppInFrontIsNoLoss() {
        var t = FieldTracker()
        t.begin(frontmost: Self.claude)
        XCTAssertFalse(t.isLeftBehind(frontmost: Self.claude)) // a bounce within one app
        XCTAssertFalse(t.isLeftBehind(frontmost: nil))
    }

    func testDivaInFrontIsNoLossAndNeitherIsAnUnknownStart() {
        var t = FieldTracker()
        t.begin(frontmost: Self.claude)
        XCTAssertFalse(t.isLeftBehind(frontmost: Wire.appBundleID)) // reactivation, settings window
        var u = FieldTracker()
        u.begin(frontmost: Wire.appBundleID) // began with Diva in front: nothing to compare
        XCTAssertFalse(u.isLeftBehind(frontmost: Self.safari))
        var v = FieldTracker()
        v.begin()
        XCTAssertFalse(v.isLeftBehind(frontmost: Self.safari))
    }

    func testOutsideADictationNothingIsLeftBehind() {
        var t = FieldTracker()
        t.begin(frontmost: Self.claude)
        t.end()
        XCTAssertFalse(t.isLeftBehind(frontmost: Self.safari))
    }
}

final class FieldRetryTests: XCTestCase {
    /// 30 Nov 15:17: presses 1.4 s and 0.2 s after an end saw no field.
    func testAPressSoonAfterAnEndRetriesOnce() {
        for seconds in [1.4, 0.2] {
            XCTAssertTrue(FieldRetry.shouldRetry(found: false, firstSinceStart: false, secondsSinceLastEnd: seconds, profileReactivates: false))
        }
    }

    func testNoRetryWhenAFieldWasFoundOrALongTimePassedOrTheProfileReactivates() {
        XCTAssertFalse(FieldRetry.shouldRetry(found: true, firstSinceStart: true, secondsSinceLastEnd: 1, profileReactivates: false))
        XCTAssertFalse(FieldRetry.shouldRetry(found: false, firstSinceStart: false, secondsSinceLastEnd: 60, profileReactivates: false))
        XCTAssertFalse(FieldRetry.shouldRetry(found: false, firstSinceStart: false, secondsSinceLastEnd: nil, profileReactivates: false))
        XCTAssertFalse(FieldRetry.shouldRetry(found: false, firstSinceStart: true, secondsSinceLastEnd: nil, profileReactivates: true))
    }

    func testTheFirstPressSinceTheStartStillRetries() {
        XCTAssertTrue(FieldRetry.shouldRetry(found: false, firstSinceStart: true, secondsSinceLastEnd: nil, profileReactivates: false))
    }
}

final class LeadingSpaceTests: XCTestCase {
    func testASpaceWhenTheCharacterBeforeIsNotWhitespace() {
        var l = LeadingSpace()
        l.decide(field: 1, before: .character("."))
        XCTAssertEqual(l.applied(to: "Donc"), " Donc") // "plaisir.Donc", 30 Nov
    }

    func testNoSpaceAfterWhitespaceOrInAnEmptyField() {
        var a = LeadingSpace(); a.decide(field: 1, before: .character(" "))
        XCTAssertEqual(a.applied(to: "Donc"), "Donc")
        var b = LeadingSpace(); b.decide(field: 1, before: .character("\n"))
        XCTAssertEqual(b.applied(to: "Donc"), "Donc")
        var c = LeadingSpace(); c.decide(field: 1, before: .unknown) // empty or unknown, nothing committed before
        XCTAssertEqual(c.applied(to: "Donc"), "Donc")
    }

    func testNoSpaceBeforePunctuationOrAnExistingSpace() {
        var l = LeadingSpace(); l.decide(field: 1, before: .character("a"))
        XCTAssertEqual(l.applied(to: ", und"), ", und")
        XCTAssertEqual(l.applied(to: "?"), "?")
        XCTAssertEqual(l.applied(to: " und"), " und")
        XCTAssertEqual(l.applied(to: ""), "")
    }

    /// Review finding: an empty Claude field after sending reports position 0;
    /// the memory of the last commit must not add a space there.
    func testAnEmptyFieldReportedAtTheStartGetsNoSpaceWhateverWasCommittedBefore() {
        var l = LeadingSpace()
        l.committed("Das war es.", field: 7)
        l.begin()
        l.decide(field: 7, before: .startOfField)
        XCTAssertEqual(l.applied(to: "Noch"), "Noch")
    }

    func testAFieldThatDoesNotSayUsesWhatDivaCommittedThere() {
        var l = LeadingSpace()
        l.decide(field: 7, before: .unknown)
        l.committed("Das war es.", field: 7)
        l.begin()
        l.decide(field: 7, before: .unknown)
        XCTAssertEqual(l.applied(to: "Noch"), " Noch")
        l.begin()
        l.decide(field: 8, before: .unknown) // another field: nothing known
        XCTAssertEqual(l.applied(to: "Noch"), "Noch")
    }

    func testTheFieldsOwnAnswerBeatsTheMemory() {
        var l = LeadingSpace()
        l.committed("Ende.", field: 7)
        l.begin()
        l.decide(field: 7, before: .character(" "))
        XCTAssertEqual(l.applied(to: "Noch"), "Noch")
    }

    func testOnlyTheFirstTextGetsTheSpace() {
        var l = LeadingSpace(); l.decide(field: 1, before: .character("a"))
        XCTAssertEqual(l.applied(to: "Hallo"), " Hallo")
        l.committed(" Hallo", field: 1)
        XCTAssertEqual(l.applied(to: "wie"), "wie") // the next chunk carries its own joining space
    }

    func testTheDecisionIsMadeOncePerDictation() {
        var l = LeadingSpace(); l.decide(field: 1, before: .character("a"))
        l.decide(field: 1, before: .character(" ")) // a later look sees the placeholder, not the field
        XCTAssertEqual(l.applied(to: "Hallo"), " Hallo")
    }
}

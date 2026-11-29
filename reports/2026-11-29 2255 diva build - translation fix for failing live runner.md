---
type: report
description: "A live translation that fails while a dictation stops no longer hangs it, and a new dictation's translation request is no longer lost."
created: 2026-11-29T22:55:53+01:00
via: autoforge
project: diva
operation: implement
spec-commit: bcd77780bbcb99b9193ee75842f48d39fed6a7b7
agent: claude/claude-sonnet-5-5
---

# Result

A live translation that fails during stop no longer hangs the dictation, and a translation request of a new dictation is no longer lost. Follow-up to `reports/2026-11-29 2157 diva build - French keyword translates dictation live.md`; commit `7795d59`.

- `Sources/Diva/Controller.swift` `requestFinalRecognition`: waits for the live runner first, then reads `translateTo`; if it ended meanwhile (or ends during the final translation), the rest is committed untranslated through `finalTextRecognized`.
- `Sources/DivaCore/Translation.swift` `TranslationQueue`: the pending slot and the runner bookkeeping moved out of the controller. A request of a newer dictation is kept when an older runner asks for work; a runner decides to end and is cleared in one main-actor step, so no pending request is left without a runner.
- Tests: `TranslationQueueTests` (2). `make test` 126 tests, 0 failures; `make check` and `make build` pass. Not installed.
- The hang fix itself has no automated test: it lives in the controller, which has no test harness; the reducer side (`testFailureWhileCommittingFallsBackToPlainCommit`) was already covered.

# Spec proposals

None.

# Questions

None.

# Worth checking

- By hand: stop a dictation right while a translation is running and French is missing/failing; it must commit the untranslated text and restore the source.
- Stale live results of the same dictation are shown in order, not dropped; the marked text never steps back (the reviewer's nit, unchanged).

---
type: report
description: "A failed recognizer start plays only the aborted tone, an orphaned dictation never commits a placeholder or rejected words, and the first-press retry no longer reactivates an app twice."
created: 2026-11-30T00:02:14+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 8cb505221216b9b62e161aba2e0614bb89185e4b
agent: claude/claude-sonnet-5-5
---

# Result

Three review findings of 0.4.0 fixed; follow-up to `reports/2026-11-29 2355 diva build - tones and graceful quit.md`, commit `a4778c6`. `make test` (142 tests, 0 failures), `make check`, `make build` pass. Not installed, not tried live.

- Controller `startListening`: the direct warning tone is gone; a recognizer that fails to start logs the reason and ends the dictation through `focusLeft`, so only the aborted tone plays after the start tone.
- Orphaned dictation: `Effect.markedTextShown(String, committable: Bool = true)`; a new wire message `Wire.ToIME.markPlaceholder` (7) carries marked text that must never be committed (the "…", "FR …" and "TR …" placeholders, a rejected dictation's words). The input method keeps only committable marked text in `Session.marked`, and its orphan end commits that (empty: clears the marks). The input method no longer compares the text with "…".
- First-press retry: skipped when the target's profile has `reactivate_after_switch` other than `never`, whose own reactivation already ran for that press.
- Tests: updated placeholder expectations and one new test (`testOnlyRealTextIsCommittableAndTheMarkSaysSo`). The input method and the controller have no test harness; those parts are checked by building only.

# Spec proposals

None.

# Questions

None.

# Worth checking

- Input method and app must be the same build: an older input method does not know message 7 and would drop placeholder marks (it is replaced when Diva starts, as always).
- By hand: end Diva hard while a translating dictation shows "FR …" (nothing committed, tone), and while a rejected dictation is marked (nothing committed).
- `ime.send(.commit, "")` clearing the marked text is still unverified in a real field (`show("")` sets empty marked text); the same empty commit is used for the orphan end without committable text.

---
type: report
description: "A command-only dictation plays no end tone, marked text is underlined with the cursor at its end, a word heard again at a window cut is dropped by audio time, and \"translated\" counts as \"translate\"."
created: 2026-11-30T17:45:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 5b6cac00caff2cd65a365a7c3da06cd22b5a5f35
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.6 built. Commits: rules and voice (`feat(rules): no end tone …`), then `ad338b3` (segmenter, marked text). `make test` (170 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live; `make check-recognition` (real model) was not run.

1. No end tone for a command only: `Dictation.commandHeard`, set when a voice command is heard; both commit paths (`finalTextRecognized`, `finalTranslationReady`) skip the end tone when it is set and nothing was committed and the rest or translation is empty. Tests: only a command (plain and with a translation mode) plays none; a command with text after it, and a dictation without a command, play it.
2. Marked text: `setMarkedText` now gets an `NSAttributedString` with a single underline and `markedClauseSegment`, selection range `(end, 0)`. Before it was a plain string with the same cursor, so the cursor was already at the end; the plain string left the look to the client, which may be why Electron showed it selected. I cannot confirm that without the app; built only. Not in the spec's reach: the leftover marked text after a Cmd-Tab stays leftover when the client drops the commit; underlined and unselected, the next dictation no longer replaces it by selection.
3. Cut by audio time: FluidAudio's `tokenTimings` exist (the app already builds `Word` start/end from them, in `Recognizer.decode`), so no text matching is needed. `Windowing.fresh` now keeps only words that start at or after the seam (`contextSeconds`): a word that starts in the confirmed audio is the same word heard again, whatever it is written as. The old rule (same text and starting soon after the last word's end) is gone. A word said twice has its own later start and stays. Tests: the two existing repeat cases still pass, a new one with a differently written repeat ("Dan," for "dann") is dropped, the existing "said twice" case stays. Limit (in the code comment): the seam is halfway between the last confirmed word and the next, so a next word that a later decode moves before the seam is lost, and a repeat moved past it is written twice; with words without a pause the margin is a few hundredths of a second. I could not check this against real audio.
4. "translated" is in the translate word list; "Diva, always translated to French" and "translated to French" parse. Versions 0.4.6.

Cmd-Tab and the early commit: no way found. Cmd-Tab is handled by the system before any app (or the input method's `handle(_:client:)`) sees the key, there is no notification before an app is deactivated (`NSWorkspace` only reports after, and the client has detached by then), and a detached Electron client ignores `insertText`. What exists is the commit request some clients send (used since 0.4.4) and the front-app check (0.4.5). Committing the marked text continuously instead of keeping it marked would avoid the loss but changes the design (marked text is how the live text is shown and revised).

# Spec proposals

None.

# Questions

None.

# Worth checking

- By hand: dictate in the Claude app, Cmd-Tab away: whether the text now stays underlined only, and whether the next dictation still replaces it.
- By hand: a long dictation through a few windows for a repeated word at a cut; `make check-recognition` and `make replay` against a kept recording would test the new seam rule with the real model.
- Decision (open): the old text-and-time rule was replaced, not kept beside the new one, as the spec asks ("by audio time, not by text").
- Input method and app must be the same build.

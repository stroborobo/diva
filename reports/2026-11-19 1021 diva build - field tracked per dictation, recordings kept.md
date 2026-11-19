---
type: report
description: "Fix run: the input method no longer reports a field that detached earlier (which could send text to another app), a World of Warcraft activate/deactivate toggle no longer ends a dictation, and every dictation is kept as WAV plus a results file for headless replay."
created: 2026-11-19T10:21:02+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-opus-5-5
---

# Result

The field check now only counts a field attached for this dictation, and text goes only into that field. A brief activate/deactivate of the same field no longer ends a dictation. Every dictation is kept as a WAV file plus a results file, and `make replay` runs one through the windowing headless.

This is a follow-up of `reports/2026-11-19 1012 diva build - seams without doubled words, tail decoded with silence.md`, after Bo's WoW checks (Diva.log 09:11–09:26).
- Commit `9efb5a7`.
- `swift test`: 61 XCTest tests and 1 Swift Testing test pass. New: 8 field tracker tests and 2 recording tests.
- `make check-recognition` passes.
- `make install` ran at 10:20; the log shows the input method answering.
- Not tested: anything in WoW, and a real dictation that writes a recording.

**Behaviour change Bo will notice:** in WoW, ⇧F12 is now refused with the warning tone unless WoW's field attaches during the press. That is the honest result of the field check. The earlier successes came from a stale flag; see B and the question.

## A. Recordings
- Per dictation, Diva writes two files into `~/Library/Application Support/Diva/Recordings/`, named by start time (`2026-11-19 101530.wav` / `.txt`):
  - the whole audio as a 16 kHz mono WAV;
  - a text file:
    - a header (audio seconds, windows, language);
    - one line per changed recognizer result (seconds of audio heard, confirmed text, marked text);
    - the final recognition;
    - `final committed:` with the text that went into the field.
- This also happens when a dictation ends by a focus change.
- Nothing deletes them, and nothing leaves the Mac.
- On by default. Off with:
  `defaults write de.stroborobo.Diva keepRecordings -bool false`
- The log notes `recording kept: <name>.wav` or why writing failed.
- Code:
  - `Sources/DivaCore/Recording.swift`: WAV encoding, file name, results text; tested.
  - `Sources/Diva/Recognizer.swift`: keeps all audio and results.
  - `Sources/Diva/Controller.swift`: `keepRecording`.
- `make replay REC="<recording>.wav"`:
  - runs the recording through `DivaCore.Windowing` with the real model, in real time, without trimming;
  - prints the final text, the recorded `final committed:` line and any doubled words.
  - Tried on the `say` speech converted to a 16 kHz WAV (tested). Real recordings will serve as fixtures once Bo has made some.

## B. Stale field and WoW
**Stale field (tested in code, seen in the log):**
- DivaIME answered `hasField` with "a controller exists". The controller was cleared only at `end`, not when its field detached.
- At 09:25:15 the WoW press passed the field check through the Claude app's controller, attached at 09:25:07 and detached right after. Text would have been written into the Claude app's field while WoW was in front.
- At 09:11:22 the same happened with an earlier Claude session.

**Fix:** `Sources/DivaCore/FieldTracker.swift` (pure, 8 tests), used by `Sources/DivaIME/main.swift`.
- The dictation's field is the client attached at `begin`, or else the first one attached after it. A client that detached before `begin` does not count.
- `hasField` now answers with the field's app bundle id. The app accepts it only when it equals the app the hotkey was pressed in. The polls line shows `x` for another app's field.
- Marked and committed text go only to that field's client. Another field gaining the focus later does not redirect the text, so the text so far is committed where it was shown. The Session comment already promised that; the code didn't do it.

**What WoW's text input client does (read from the log, cause inferred):**
- WoW attaches the input method only when it becomes the active app. Seen at 09:19:13, 09:19:43, 09:20:29, 09:25:24 and 09:25:27. Most of these are an attach and a detach 1–2 ms apart.
- It never attached on Diva's `TISSelectInputSource` while WoW was in front: 09:11:30, 09:11:38, 09:14:39, 09:16:13, 09:16:17, 09:19:36, 09:19:39.
- At 09:19:36, Diva was already the selected source at the press, and the Return-before key went into WoW. It still did not attach.
- At 09:25:27, WoW attached Diva while the selected source was the US layout (restored 3 s before). WoW's input context still held Diva as its source.
- At 09:25:54, text appeared in WoW through a client attached at 09:25:27 and detached 1 ms later. WoW's client takes text while inactive.
- Inferred: WoW keeps its `NSTextInputContext` inactive and activates it only for a moment (on app activation, and while text arrives). macOS sends an input source change only to active contexts, so a switch while WoW is in front never reaches it. Its binary has the full text input client (`setMarkedText:…`, `insertText:…`, `firstRectForCharacterRange:…`), so it can take text; it just doesn't stay active.

## C. Dictation ending in WoW
- At 09:25:05, 09:25:24 and 09:26:02 the same client sent attach + detach (and at 09:25:05 a commit request) within a few milliseconds while text arrived. DivaIME took every detach as the field losing the focus, and the app ended the dictation.
- At 09:19:21 the end came from WoW asking to commit, with no attach near it. Diva's Return-before had most likely closed the chat Bo had opened by hand.
- **Fix:** a detach or commit request now counts as a lost focus only if no activate of the same client comes within 0.15 s before or after it. The check runs 0.16 s later.
  - The real rules still hold, tested: another field, even in the same app, is a new client and ends the dictation; a detach with no activate nearby ends it.
  - The log now shows `commit, N characters`, `asked to commit by <app>`, and `activate and deactivate of the same field: not a focus change`.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 10:20.
2. TextEdit: dictate once, then click into a second TextEdit document during a second dictation. Expected: the first works as before; the second ends and the text so far stays in the first document.
3. WoW, with the chat open by hand and the profile's Return before/after off: press ⇧F12. Expected: refused with the warning tone, the polls line all `0` (no WoW attach during the press). This confirms the analysis.
4. WoW, the same, but with Diva selected in the input menu before switching to WoW: press ⇧F12, speak a few sentences, wait past the first commit. Expected: it keeps listening past the first commit, with a `not a focus change` line in the log.
5. Afterwards, look into `~/Library/Application Support/Diva/Recordings/`: one `.wav` and `.txt` per dictation.

# Spec proposals

## Field check for apps whose text client is only briefly active
- Where: `spec/files/Diva - Spec.allium`, FieldFound / has_text_field.
- Proposal: per profile, "Feld ohne Prüfung": skip the field check and write to that app's client from its last activation. Only for that app; never another app's client.
- Reason: WoW never attaches the input method on an input source switch, so the field check can never pass there by itself.

# Questions

## How should Diva work in WoW?
From: `spec/files/Diva - Spec.allium`, HotkeyStartsDictation / FieldFound. The field check is now honest, and WoW fails it, because WoW attaches only when it becomes active.
- [ ] A: Profile option "Diva bleibt Eingabequelle":
  - Diva stays selected as the input source while that app is in front, and Diva accepts the app's client from its last activation.
  - When not dictating, DivaIME passes every key through unhandled (`handle` returns false), so typing and game keys work.
  - Visible: the input menu shows Diva in WoW.
  - Risk: with the chat closed, text goes to WoW's client with no edit box. Probably dropped, untested.
- [ ] B: The field check accepts the target app's last client (as in the spec proposal), without keeping Diva selected. That client only exists after WoW was activated once while its context held Diva, which A guarantees and B does not.
- [ ] C: Re-activate WoW after the switch (activate another app, then WoW). Rejected by me: a visible flicker in a full-screen game.
- [ ] D: Switch before Return-before instead of after. Refuted by the log: at 09:19:36 Diva was already selected, the Return went into WoW, and nothing attached.

# Worth checking

- **Field target fixed per dictation:** marked text no longer follows a newly focused field, even in the same app. Before, it went to whichever client activated last.
- **Focus loss reported 0.16 s later:** the rest of the text is committed 0.16 s later after a focus change. During that time the user may already type into the new field. The text still goes to the old field, because the target is fixed.
- **The 0.15 s toggle window** comes from WoW's pairs, which were 1–35 ms apart. A real focus change that also re-activates the same client within 0.15 s would not end the dictation. I know of no such case.
- **Recordings privacy:** they hold the dictated speech and text in plain files, with no limit on size or age, as Bo decided. About 2 MB per minute of audio.
- **Replay check:** the replay of the untrimmed `say` WAV showed "das Das" once, where the trimmed check run is clean. Timing varies per run, so it is a single sample, not a pattern.

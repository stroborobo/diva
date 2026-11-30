---
type: report
description: "Clicking into another app mid-dictation now ends the dictation even when the field's client bounced just before; \"an\", \"aus\" and \"auf\" count as \"on\" and \"off\" in voice commands."
created: 2026-11-30T14:42:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: d730e049260047d1479ead2877542c4efa7bd22c
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.3 built (German on/off), and the 30 November focus bug fixed (no spec change). Commits `3ed9ed1` (focus) and `c3e6d49` (voice words, version). `make test` (150 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live.

- Root cause of the focus bug: `FieldTracker.isTakenOver` called a field switch a toggle whenever the dictation's client had activated within 0.15 s of the other client attaching. In the log the Claude app's client bounced (detach, attach, commit request, detach) at 47.779–47.782 and Finder's field attached at 47.827, 45 ms later: the bounce counted as "the dictation's client attached close to it", so nothing was sent to the app. Every later switch repeated it, so no aborted tone, no commit into the original field. The "same field" log line came from the detach check, which was correct for the bounce itself.
- Fix: `isTakenOver(by:)` now decides by order and current state, not distance: the other client is attached now and attached after the dictation's client last did. A dictation client that attaches again after the other one (the user came back) still ends nothing; WoW's own toggles are unchanged (they never involve another app's client attaching later).
- Tests: `FieldTrackerReplayTests` got the 14:26:47 log as a replay (ends at 47.827) and the user-returns case (ends nothing). I did not run the first one against the old code; the old logic returns false for it by reading (the target's last activate is 47.780).
- Voice (0.4.3): `VoiceCommand.aliases` maps "an" to "on" and "aus", "auf" to "off" (with "into" to "to"), also for words still being spoken ("translation au" stays `incomplete`). Tests for the five phrasings and the partial words. Versions 0.4.3, README status line.

# Spec proposals

None.

# Questions

None.

# Worth checking

- Live: dictate in one app, click into Finder: aborted tone, marked text committed in the original field, input source restored. The input method and the app must be the same build (the input method changed).
- Decision (open): "an"/"aus"/"auf" are mapped at the word level, so they also count inside "from now an" and "no more translation"; harmless, since no pattern uses those words otherwise.
- Not checked: the sliding-window commits that went into Finder were a consequence of the missing focus loss; `clientIsTheField` still guards by the client's reported app and was not changed.

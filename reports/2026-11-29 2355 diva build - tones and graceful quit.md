---
type: report
description: "Diva plays different tones for start, end and an unexpected end; make install and logout commit a running dictation first; an orphaned dictation now commits its marked text."
created: 2026-11-29T23:55:04+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 8cb505221216b9b62e161aba2e0614bb89185e4b
agent: claude/claude-sonnet-5-5
---

# Result

Diva now plays a tone at start (Pop), at the end of a commit (Glass) and when a dictation ends without your stop (Sosumi); `make install` and logout quit a running Diva like Quit. Built from spec 0.4.0, commit `4e0f82c`. `make test` (141 tests, 0 failures), `make check`, `make build` pass. Not installed; none of the tone, quit or restart behaviour was tried live.

- `Sources/DivaCore/Rules.swift`: `Tone` and one effect `tonePlayed(Tone)` replace the warning and command tone effects; start tone after `listeningStarted`, end tone after the commit rules (also the translated one), aborted tone when focus leaves a listening dictation. A rejected dictation plays no end tone (the spec lists none).
- `Sources/Diva/Controller.swift`: tone to system sound (Pop, Glass, Sosumi, Tink, Basso/Funk); SIGTERM is handled like Quit (`DispatchSource` signal source); the first field check since the start reactivates the target app once when no field attaches.
- `Sources/Diva/main.swift`: an app delegate answers a termination request with Quit when a dictation runs (cancel, then the quit effect terminates after the commit).
- `Sources/DivaIME/main.swift`: when the app is gone, the input method now commits the marked text as it stands (the "…" is dropped, an empty commit clears it) and plays the aborted tone. The spec says this was built in 0.1.1; the code only ended the dictation, so it is new here.
- `Makefile` `install`: sends SIGTERM, waits up to 10 s for Diva to quit, then ends it hard.
- Version 0.4.0 in both Info.plists, README section "Tones and quitting".

# Spec proposals

## First press after a restart
- Where: `Diva - Spec.allium`, the paragraph after InputMethodEndsOrphanedDictation
- Proposal: name the cause once known; at start Diva terminates the old input method process (`System.swift`, install step) while a field may still be bound to it.
- Reason: that is my hypothesis, not shown.

# Questions

None.

# Worth checking

- First press after `make install` (the 29 November refusal): the cause was not reproduced; the fix is the spec's suggestion, one reactivation of the target app (`reactivate(id, .always)`) and one more field poll at the first dictation since the start. If it still refuses, the log line "no field attached at the first dictation since the start" shows whether the retry ran.
- By hand: end Diva hard during a dictation: the marked text should be committed and Sosumi plays after about 2 s; `make install` during a dictation: the text is committed, then Diva restarts.
- Decision (open: which sounds): Pop, Glass, Sosumi, Tink, Basso, all system sounds. The start tone plays while the microphone is already on, so the microphone may hear it; the 1.5 s speech threshold should keep it from counting as speech, not tested.
- Decision: the end tone plays after the key after commit, as the spec orders it.
- A logout while a dictation commits waits for the commit (the delegate cancels the first termination); if macOS gives up on Diva it ends anyway.

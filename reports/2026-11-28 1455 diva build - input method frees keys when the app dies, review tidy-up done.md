---
type: report
description: "0.1.1: the input method stops swallowing keys when Diva is gone, failed writes and hotkey registration show in Diva.log, plus the review's tidy-up in code, tests and repo."
created: 2026-11-28T14:55:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: d68d311c8e0f103f06af75d1cf4b6828a52287c8
agent: claude/claude-sonnet-5-5
---

# Result

0.1.1 built from the review's task list; behaviour is unchanged except fixes 1 to 4. `make test` was green before any change (86 XCTest + 1 swift-testing) and is green after (105 XCTest, all on XCTest). `make check-recognition` passed twice (once on the new text, once after the code changes: no doubled words, no capitals at seams, none lost, tail present). `make build IDENTITY=-` builds and signs. Nothing was pushed. Commits: `3467880` (repo tidy-up), `93d720a` (code, tests).

Fixes
1. **Keys after a dead app.** The input method (`Sources/DivaIME/main.swift`) now runs a 1 s timer during a dictation; after 2 looks in a row without the app's port (`AppWatch`, pure, in `Sources/DivaCore/Wire.swift`, tested in `AppWatchTests`) it sets `dictating = false` and ends the tracker (`endDictation`). At start, the app switches to the ASCII-capable layout if Diva's source is still selected (`InputSource.leaveDiva`, logged). Not tested live: that needs a kill during a real dictation.
2. **Failed writes.** A `.commit` or `.mark` that gets no reply is logged in `Diva.log`; `sendToApp` in the input method checks the status and logs a failure. The reducer still counts the text as committed (not changed).
3. **Hotkey.** `hotkeyPressed` looks up the frontmost app once; the event uses that lookup.
4. **Registration.** `Hotkey.register` checks `InstallEventHandler` and returns the failing call; it goes to `Diva.log`. All failures the app owns now use `DivaLog` (no `NSLog` left in `Sources/`).
5. **Final rest.** `finalRest(final:committed:)` in `Rules.swift`, with tests. The saved transcript uses `committedSoFar` plus that rest.
6. **Field check order: the order is right, no code change.** The reducer emits `fieldCheckRequested` last and `Controller.run` awaits the switch and the reactivation before it starts the check task. Log of 28 Nov 14:28:00: switched to Diva +15 ms, reactivation decided +22 ms, polls from +180 ms. The reader's claim does not hold. The comments were right; I only reworded the garbled one above `hotkeyAt` and put the order into the comment of `startFieldCheck`.

Tidy-up (code): unused `Codable`, `Recognizer.languages`, `Confirmation.cutTime`, and the `FluidAudio` import in `Controller.swift` removed. `BundleVersion` drops trailing zeros so `==` and `<` agree. `ProfileStore`: suggestion independent of set order, one `fail` for all error strings, `isBool` everywhere, `distance` with early returns. `Audio.sampleRate`, `Speech.chunkSamples`, `Hearing.minimumSamples`/`minimumFinalSamples`/`trailingSilenceSeconds`; preroll is documented as one chunk (constant removed); comments tie `Steady.agreeing` and the `Rules.swift` waits to the spec config names. Shell numbers are named (`Timing` in `Controller`, `IMEPort` timeouts, `Recognizer` buffer, idle and drain pauses); log texts derive from them. `Windowing.seam` split out, `Controller.run` cases moved to private methods, one binding helper in `UI.swift`, one input source listing in `System.swift`, one `DateFormatter` per use site. Comments no longer name a person; `IMEInstall` header rewritten.

Tidy-up (repo): `tasks/` and `reports/.gitkeep` deleted (the build skills did not need `tasks/`); `ime-spike/` is now `probe/ime-spike/`; `de-long.txt` is a new invented text (no place name, ends "komisch, komisch"); `probe/README.md` and README reworked as listed (requirements, make targets, `probe/`/`spec/`/`reports/`, Telekin and `Bo_Diva`, recordings, other engines' model licenses); `asr-bench/Package.swift` says five engines; `CLAUDE.md` has the build facts; `make clean` added (the builder rules ask for it, it did not exist); the bundle copy in `make build` now fails when no bundle matches; the build-number comment is in.

# Spec proposals

## Input method ends a dictation when the app is gone
- Where: `Diva - Spec.allium`, the rules for the input method / dictation end.
- Proposal: say that the input method ends the dictation on its own when Diva's port is gone, and that Diva leaves its own selected source at start.
- Reason: both are behaviour now; the spec is silent.

# Questions

## Is the Nemotron Core ML port licensed OpenMDW or NVIDIA's evaluation license?
From: review, README task "model licenses of the other engines". A web search showed the FluidInference card tags `openmdw-1.1` while its text names NVIDIA's evaluation license; a discussion asks the same and I found no answer. README says "treat as non-commercial until settled".
- [ ] A: keep that wording
- [ ] B: Bo checks the card and the README gets the real license

The Whisper large-v3-turbo model license (MIT) in the README is from memory, not looked up.

# Worth checking

- By hand, on Bo's test list: kill Diva (`pkill -x Diva`) during a dictation and type; keys should work again within about 2 s. Start Diva with its source selected: it should switch back (look for "still selected" in `Diva.log`). Not run here: a check would take Bo's focus.
- `leaveDiva` switches to the ASCII-capable layout, not the source before the dictation: that source is unknown after a crash.
- `flake.nix`, `flake.lock` and `.envrc` deleted: the flake provided no tools (empty list, unused env). `.direnv/` left the `.gitignore` with them. `direnv exec .` still works without an `.envrc`.
- `probe/nameless-row/main.swift` deleted as the review says (nothing built it); the builder rules say nothing tried is thrown away. Git history keeps it; `probe/README.md` says so.
- `FieldTracker.end()` now drops the entries of detached clients but keeps the attached one: the next `begin` makes it the target and `fieldApp` reads its app (test added). `Session.controllers` is pruned on deactivate unless the client is the dictation's target (a late commit after a focus loss needs it) and again at the dictation's end.
- A stale recognition reaching the next dictation (only reported): it cannot in practice. The recognizer loop is cancelled and awaited before the next start, and a result already handed to the main actor is ignored unless a dictation is `listening`; a new one needs a hotkey and at least 150 ms for the field check. Only a main actor blocked for that long could let one through. No counter added.
- Two reworded comments in `asr-bench/Sources` that named a person (not on the review's list, same rule).
- `make clean` was only read, not run (it would delete the build the check just made); `make build` and `make check-recognition` ran.
- Swift warning about `Wire.ToIME` not being `Sendable` in `System.swift` was there before; left.

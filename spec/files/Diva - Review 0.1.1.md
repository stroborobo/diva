# Diva - Review 0.1.1

Part of the spec snapshot for 0.1.1. The behaviour in `Diva - Spec.allium`
stays as it is; this file lists what the 0.1.1 run changes. Three readers
reviewed the code and the repo on 28 November 2026; the owner accepted the
points below.

# Overview

## Limits (fixed)

- No new features, no change of architecture: Diva stays a prototype.
- Behaviour visible to the user stays the same, except where a fix below
  says otherwise.
- Tuned numbers keep their values: the speech threshold, the context
  seconds, the number of agreeing decodes, `Windowing.shift`,
  `skipTolerance`, the pause cut. They may get a name or a comment.
- Prefer deletion over addition.
- First step of the run: `make test` must be green before any change; say
  so in the report if it is not.

## Fixes (decided)

1. **Input method keeps swallowing keys when the app is gone.**
   `Sources/DivaIME/main.swift`: `handle` returns `Session.dictating` for
   every key down, and only `.end` from the app clears it. If Diva dies or
   is killed during a dictation (`make install` does `pkill -x Diva`), every
   key in every field is swallowed until the user switches the layout by
   hand. Required: when the app's port is gone, the input method ends the
   dictation on its own (`dictating = false`, `tracker.end()`); when the app
   starts and finds Diva's input source still selected, it switches back.
   Leave a check that covers the input method's side as far as it is pure.
2. **A failed write to the input method is silent.**
   `Sources/Diva/Controller.swift`, the `.commit` and `.mark` sends: the
   reply is discarded, the reducer has already counted the text as
   committed. Required: log a failed `.commit` (and `.mark`) in `Diva.log`.
   Same for `sendToApp` in the input method: check the status, log a
   failure.
3. **The hotkey reads the frontmost app twice.**
   `Controller.hotkeyPressed`: reuse the first lookup for the event, so the
   logged profile is the one used.
4. **A failed hotkey registration is only an `NSLog`.** Write it to
   `Diva.log` too, and check the status of `InstallEventHandler`. Use
   `DivaLog` for all failures the app owns instead of a mix with `NSLog`.
5. **Final rest.** The rule "final text minus committed, nothing if it does
   not extend the committed text" lives inline in `Controller.swift`. Move
   it into DivaCore as one pure function with a test. The saved transcript
   uses the locally captured committed text plus that rest.
6. **To verify with the log, not to change blindly:** a reader claimed the
   field check can start before the switch to Diva and the reactivation
   have finished (`Controller.run`, `.fieldCheckRequested`). The reducer
   emits the check last, so this may be wrong. Read the order, state in the
   report which it is, and correct either the code or the two comments
   that describe the order.

## Tidy-up in the code (decided)

- Delete what is unused: `Codable` on `Reactivation`, `ProfileKey` and
  `Profile`; `Recognizer.languages`; an unused `import FluidAudio`;
  `Confirmation.cutTime` if only its test reads it;
  `probe/nameless-row/main.swift` if nothing builds it.
- `BundleVersion`: `==` and `<` must agree (drop `Equatable` or pad the
  same way).
- `ProfileStore`: the "did you mean" suggestion must not depend on set
  order; build each error string in one place; use `isBool`; simplify
  `distance` with early returns.
- One named constant for the sample rate; names that say the unit
  (`minimumSamples`, `chunkSamples`); `Hearing.preroll` either works for
  more than one chunk or says "at most 1"; a comment that links
  `Steady.agreeing` and the timing constants in `Rules.swift` to their
  spec config names.
- Name the unnamed numbers in the shell (IPC timeouts, poll counts and
  intervals, the minimum audio length, the drain and idle sleeps, the
  buffer size); log texts derive from the constants.
- `Windowing.update`: split the seam arithmetic into a private helper.
  `Controller.run`: move the long inline cases into private methods. Do
  not split `reduce`.
- `UI.swift`: one helper for the three near-identical profile bindings.
  `System.swift`: one input source listing instead of two.
- `FieldTracker.end()` also clears what belongs to the ended dictation,
  if that is safe; `Session.controllers` in the input method is pruned on
  deactivate, if a late show or commit does not need the entry. Say in the
  report what was decided.
- One `DateFormatter` per use site instead of one per call.
- Comments: explain the reason, carry no history and no person. Reword
  "Bo's Mac", "found on Bo's Mac", "then Bo switched", "was: still
  attached", the garbled comment above `hotkeyAt`, the `IMEInstall` header
  that no longer matches the code. Test names say what is checked, not
  where the keys came from.
- Tests: all on XCTest; add the missing ones for `Hearing.decoded`,
  `Hearing.finish`, `ProfileFile` save and load against a temporary file,
  and the reducer cases while quitting and with no key after commit.
- Makefile: copying the resource bundles must fail when none matches, or
  carry a comment why it is optional; a comment that two builds in the
  same minute share a build number.

## Tidy-up in the repo (decided)

- Delete `tasks/` and `reports/.gitkeep`. If the build skills need
  `tasks/` during the run, remove it again before the last commit.
- Move `ime-spike/` to `probe/ime-spike/`; adjust the README and the
  Makefile.
- Keep `probe/` and `reports/`. Reports that exist are never changed.
- `probe/windowed/audio/de-long.txt`: replace the text with an invented
  German text of about the same length and pace, without a place name; it
  must still end in "komisch, komisch", which `make check-recognition`
  expects. Run that check once if the model is on disk; otherwise say so.
- `probe/README.md`: neutral wording instead of a person's name and
  recording ids.
- README: a short requirements block (macOS 26 or later, Xcode, a signing
  identity and what `IDENTITY=-` costs, the German interface, the model
  download); the make targets `check-input-source`, `check-recognition`
  and `replay`; one line each for `probe/`, `spec/` and `reports/`; one
  phrase each for Telekin and the `Bo_Diva` add-on; a sentence that every
  dictation is kept as audio and text under
  `~/Library/Application Support/Diva/Recordings/` and is never deleted
  automatically; the model licenses of the other engines `asr-bench`
  downloads.
- `asr-bench/Package.swift`: the comment says four engines, there are
  five.
- `CLAUDE.md` holds only a heading: give it the two or three facts a
  builder needs (how to build, test and install), or delete it.
- `flake.nix`: remove the commented-out template; keep the flake only if
  it provides something.
- `.claude/` stays tracked as it is.

## Not part of this run

- The chat field and Diva getting out of step in World of Warcraft: a
  matter for a later plugin.
- A stale recognition reaching the next dictation (a counter per
  dictation): only report whether it can happen.
- Caching the remote port in `IMEPort.send`.
- A menu line for a failed hotkey registration.

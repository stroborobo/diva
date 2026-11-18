---
type: report
description: "Estimate: the recognizer side is feasible with the existing spike; the 'one bundle in /Applications' layout and the synthetic-hotkey path need a decision."
created: 2026-11-18T21:40:00+01:00
via: autoforge
project: diva
operation: estimate
spec-commit: c4fb494fdb18525bdd2601a8b735af8481c4d5e9
agent: claude/claude-sonnet-5-5
---

# Result

Estimate: read the spec, the spike and FluidAudio's sliding-window API; probed a global hotkey with synthetic key presses and input-source listing. Two probes are inconclusive (Accessibility not granted, spike IME not installed); the rest is read, not run.

Probes are in `probe/hotkey-synthetic/` and `probe/tis-enable/`, with one line each in `probe/README.md`.

- Recognizer: FluidAudio's `SlidingWindowAsrManager` gives `confirmedTranscript`, `volatileTranscript` and `finish()`, which fit TextHeard and DictationCommits directly (read).
- Hotkey: `RegisterEventHotKey` for ⇧F12 registers without permission (tested). Whether Telekin's synthetic press fires it is not shown (see Questions).
- Language: the recognizer's `language` is a script-filter hint for the multilingual model, not an ISO-code selector (read).

# Spec proposals

## Say where the input method lives
- Where: Scope ("an input method in the same bundle") and Delivery ("installed into /Applications").
- Proposal: state that the IME is a second bundle (or the same bundle) installed in `~/Library/Input Methods`, and that `make install` puts the menu bar app in /Applications and the IME there.
- Reason: macOS only loads input methods from `~/Library/Input Methods` or `/Library/Input Methods`; the spike lives there. The build must decide this anyway (see Questions).

## Specify how the app talks to the IME
- Where: SystemEvents / TextCommittedIntoField, MarkedTextShown.
- Proposal: say the transport is free (open), so the build may pick one (e.g. distributed notifications or a Mach/XPC service).
- Reason: with the app and IME as two processes, this is the largest unspecified piece; allowing the simplest transport avoids a question later.

# Questions

## Bundle layout: one process or two?
From: Scope, Delivery. The spike is a single process that is the IME and does the recognition, in `~/Library/Input Methods`. The spec wants a menu bar app (model, microphone, hotkey, settings) plus an IME that "only writes what the app gives it", delivered into /Applications.
- [ ] A: Two bundles: Diva.app in /Applications, DivaIME.app in ~/Library/Input Methods, installed by `make install`; the app signals the IME.
- [ ] B: One bundle in ~/Library/Input Methods that is both (spike layout); a menu bar item and settings inside the IME process. Simpler, but not "/Applications".
- [ ] C: Diva.app in /Applications that contains the IME bundle and copies it to ~/Library/Input Methods at first start.

## Does the hotkey fire on Telekin's synthetic presses?
From: Yardstick 1, SystemEvents. A Carbon hotkey registers fine; synthetic CGEvents did not trigger it in my probe, but without Accessibility trust, so this is unproven. Event-tap based hotkeys need Accessibility or Input Monitoring permission, which the spec doesn't mention.
- [ ] A: Accept Carbon first; if Telekin's presses don't fire it, fall back to a CGEvent tap and ask for Input Monitoring.
- [ ] B: Spec names which permission Diva may require.

## Which permission does the Return key press need?
From: Profile (Return before start / after commit). Posting key events to another app needs Accessibility. Same permission question as above; the menu lines list only the microphone.
- [ ] A: Add a warning line for a missing Accessibility permission.
- [ ] B: Leave it silent (violates "Loud over silent").

# Worth checking

- Language hint: I read the profile's ISO code as input to FluidAudio's `Language` enum; unsupported codes fall back to detection (open, not recorded in README yet because there is no code).
- Probes use the system toolchain, not `direnv exec`; swiftc compiled them without a package.
- The probe for enabling the input source from code was not run: nothing installed, and installing an IME changes the user's input source list, which an estimate run should not do.

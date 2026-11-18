---
type: report
description: "Diva 0.1.0 builds, signs and passes its 26 rule tests; live dictation, the input method and the hotkey were not tried on the real UI and need Bo's hand checks."
created: 2026-11-18T22:25:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 2a3f7a6899804a602f6317355427f0e5dea7a6d8
agent: claude/claude-sonnet-5-5
---

# Result

Diva 0.1.0 is built: menu bar app plus input method, signed, `make install` ready; the spec's rules run as a tested pure state machine. Nothing was tried on the real UI after Bo's request to stop opening windows: dictation into a field, the hotkey, the settings window and the Return keys still need hand checks (below).

What works (tested headless):
- `swift test`: 26 tests pass (`Tests/DivaCoreTests`): all dictation rules (starting/listening/committing, refusal order, FocusLeaves, quit, commit order), the strict `profiles.json` reader, the segmenter. The rules tests passed on first run, so no red phase was observed for them.
- `make build`: `build/Diva.app` with `DivaIME.app` inside, both signed "Apple Development", `codesign --verify --strict` ok.
- Recognizer windowing on a real 13 s WAV in real time (`probe/windowed`): live text from about 0.5 s of audio, 0.04–0.3 s per decode (debug build), segment stays ≤ ~8 s.
- Early in the run, before Bo's request, Diva was started once from `build/`: the app port came up, the input method was copied to `~/Library/Input Methods` and registered. I removed that copy again afterwards; macOS may still remember the registration until the next login.

Where it lives: `Sources/DivaCore` (rules, profile file, segmenter, wire), `Sources/Diva` (macOS edge, recognizer, controller, UI), `Sources/DivaIME`, `Makefile`, `Resources/*.plist`, `probe/` (+ `probe/README.md`), `tasks/`.

## Hand checks for Bo (nothing here was tried)

1. `make install`; Diva opens its settings window (something is missing on a fresh Mac).
2. System Settings → Keyboard → Text Input → Input Sources → "+" → add "Diva". The settings window then shows the input source as ready after it comes to the front. (Programmatic enabling does not work, see Questions.)
3. Click "Freigeben" for the microphone; click "Herunterladen" only if the model line says "fehlt".
4. TextEdit: press ⇧F12, speak English; text should stand after about 1 s, change while you speak; ⇧F12 again commits; your own layout is active again (yardstick 4).
5. Long German dictation in Claude Code: speed at the end like at the start (yardstick 2).
6. Add a profile for World of Warcraft with "Return vorher" and "Return nachher", grant Accessibility; Telekin's ⇧F12 should open the chat, dictate, and the next press commits and sends. This is also the test whether a synthetic press fires the Carbon hotkey (not shown by my probe, see Questions).
7. Press ⇧F12 with no text field focused (e.g. Finder): warning tone, no input source switch.
8. While dictating, click another app: the text so far stays in the first field, no Return.
9. While dictating, choose "Beenden": Diva commits first, then quits.
10. Edit `~/Library/Application Support/Diva/profiles.json` with a wrong key: the settings window shows the error and "+" is disabled.

# Spec proposals

## Required: the recognizer cannot be FluidAudio's SlidingWindowAsrManager
- Where: Technique ("streamed through its sliding-window manager"), TextHeard `@guidance`.
- Proposal: say "Parakeet v3 through FluidAudio's `AsrManager`; Diva windows the audio itself: it decodes the audio since the last confirmed word again and again, and confirms words from a segment length of about 8 s, keeping the newest 3 s volatile". Drop the 10 s confirmation figure.
- Reason: tested (`probe/sliding-window`): the manager shows no text before its first window is full (13.6 s with `.streaming`, ~7 s with chunk 1 s, ~9 s with 2 s); `hypothesisChunkSeconds` is not used. That breaks the fixed yardstick 1 (text after about 1 s). Decision rules level 2 (purpose on first use) beats the decided means. `probe/windowed` and `Recognizer.swift` do it with `AsrManager` and bounded cost.

## Required: Diva cannot enable its own input source
- Where: Delivery, AppStarts comment ("Diva installs and enables its own input source itself").
- Proposal: "Diva installs and registers it; the user adds it once under System Settings → Keyboard → Text Input → Input Sources. Until then input_source_failure says where."
- Reason: tested on macOS 27.2: `TISEnableInputSource` returns noErr and changes nothing; `TISSelectInputSource` then fails with -50 (`probe/README.md`).

## Local ports are readable by other processes of the same user
- Where: Fixed ("What I say stays on the Mac … only into the text field").
- Proposal: allow "a local message port, reachable by the user's own processes" or name another transport.
- Reason: the open point "how the app passes text" needed a transport; a CFMessagePort pair is the simplest one that is not a broadcast. Any process of the same user can still connect to it. A Mach service with an audit-token check would be stricter, at a cost.

# Questions

## Does Telekin's synthetic ⇧F12 fire the hotkey?
From: Yardstick 1, Open (hotkey). Carbon `RegisterEventHotKey` registers without any permission. My estimate probe could not show synthetic presses firing it because the poster had no Accessibility (inconclusive); I did not repeat it after Bo's stop request. Hand check 6 answers it.
- [ ] A: if it fails, the spec accepts Input Monitoring for a `CGEventTap` fallback.
- [ ] B: if it fails, Telekin posts at another tap location (Diva's hotkey stays Carbon).

## Is the field check by input source switch acceptable?
From: HotkeyStartsDictation, FieldFound. Without Accessibility (spec: only needed for Return keys) Diva cannot ask macOS for the focused element. It switches to Diva's input source and waits up to 300 ms for the input method to attach to a field, and switches back if none does. Observable result is the same, but the layout flickers when there is no field, and WoW's chat field may not attach an input method at all (untested).
- [ ] A: keep it.
- [ ] B: use Accessibility for the check (then Accessibility is needed for every profile).

# Worth checking

- Recognizer deviation (above) and its sizes: 8 s / 3 s / pause 0.1 s are my numbers, tuned on one clip; the cut can land mid-word ("Whispergel" | "Gelney" in the probe).
- `HotkeyRefused` priority: model, microphone, input source, Accessibility (only for profiles with Return); `no_text_field` only after the field check.
- Microphone `undecided` refuses (spec change from the earlier snapshot); the permission is asked only through the settings button, as the spec says.
- Keys typed while Diva dictates are swallowed by the input method; the spec says nothing.
- A final text that does not extend what is committed adds nothing ("text is never taken back"); same for confirmed text.
- IME commits into the controller that was active when dictating began; focus loss reports `FocusLeft`, the app then commits the marked text into that client.
- `make install` replaces `/Applications/Diva.app` without asking and opens it; `make uninstall` removes the app and the input method copy.
- Not done: no UI test, no live microphone test, no WoW test, no profiles.json UI test.

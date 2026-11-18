# Implementation Plan: Diva 0.1.0

Spec: `spec/files/Diva - Spec.allium`, source commit `2a3f7a68…`.

## Overview

A menu-bar-only app `Diva.app` (model, microphone, hotkey, settings, warnings)
with a thin input method `DivaIME.app` inside it (`Contents/Resources`), copied to
`~/Library/Input Methods` and registered at start when missing or older. The app
streams the microphone through FluidAudio's `SlidingWindowAsrManager` and hands
`confirmed`/`volatile` text to the IME, which commits and marks it in the focused field.

## Architecture decisions

| Decision | Why |
|---|---|
| SwiftPM package, three targets: `DivaCore` (pure library), `Diva` (app executable), `DivaIME` (IME executable). `Makefile` assembles both bundles and signs with "Apple Development". | Spike layout reused; `make install` is Delivery. |
| `DivaCore` is a pure state machine: `(State, Event) -> (State, [Effect])` mirroring the spec rules; no AppKit. | Rules (HotkeyStarts/Refused, FieldFound, TextHeard, DictationCommits, FocusLeaves, Quit) are tested without macOS. Side effects stay at the edge. |
| Open point, text transport app → IME: a local `CFMessagePort` pair (one per direction), private names, no network. Tried in task 3; fallback Unix socket in `~/Library/Application Support/Diva/` (mode 0600). | `DistributedNotificationCenter` is readable by other processes, which would break the fixed point "text goes only into the text field". |
| Open point, profiles: JSON file `~/Library/Application Support/Diva/profiles.json`, strict decode (unknown key = error shown in the settings window, file left untouched). | Spec Defaults: strict input. Written atomically. |
| Open point, hotkey: Carbon `RegisterEventHotKey` (no permission). Decided by probe in task 2; fallback: `CGEventTap` would need Input Monitoring, which the spec forbids, so a failing probe is a Question. | Spec: must fire on Telekin's synthetic presses without permission. |
| Return presses: `CGEvent` posted to the HID tap, only when Accessibility is granted (spec rule). | Matches HotkeyRefused. |
| Language hint: Profile.language stores a FluidAudio `Language` raw value; menu lists `Language.allCases`. | Spec: "one of the recognizer's languages". |
| Model stays loaded until quit; one `SlidingWindowAsrManager` is `reset()` per dictation. | Spec Technique. |

## Dependency graph

```
DivaCore (rules)  ─┬─ Profiles store ────────────┐
                   ├─ Hotkey (probe) ────────────┤
IME bundle + IPC ──┼─ Recognizer (mic→text) ─────┼─ Dictation wiring ─ Return keys + field check
install/register ──┘                             │          │
                                       Menu + Settings ─────┴─ Quit/focus ─ Install, perf, README
```

## Task list

Tasks and checkpoints are in `tasks/todo.md` (same order, with acceptance criteria).

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Synthetic ⇧F12 (Telekin) doesn't fire the Carbon hotkey | High (yardstick 1) | Task 2 re-runs the estimate probe with Accessibility granted to the poster; if it fails → Question, no silent fallback. |
| Detecting "focused text field" without Accessibility (the spec asks Accessibility only for Return keys) | High | Task 8: query via the IME (switch source, `activateServer` with a client within a timeout) instead of AX; decided as open point if it works. |
| IME enabling from code (`TISEnableInputSource`) not verified (estimate didn't install one) | Med | Task 3 tests it with the real IME; if macOS needs System Settings, the "Eingabequelle fehlt: <reason>" path carries it. |
| Cross-process latency/IPC for per-recognition replace | Med | Task 3 measures round trip; first text should stand ≤ ~1 s. |
| Sliding-window model load ~16 s, CoreML warm-up | Low | Menu shows "Modell lädt …"; refusal tone before ready. |
| Marked text + game (WoW) chat field behaviour | Med | Manual check at checkpoint 3; not automatable. |
| Microphone permission across rebuilds | Low | Stable signing identity. |

## Open questions

- Q1 (task 8): field detection without Accessibility — see Risks. Proceeds with the IME-based check unless it fails.
- Q2: Telekin synthetic press — see task 2; Bo's real Telekin test is manual and can't be run in this run.

Marked tasks depend on these: 2, 8.

## Second run: spec snapshot 05b5441

The spec adopted the first run's two required updates (own windowing, no programmatic enabling) and added: the switch to Diva's input source happens at start (before the field check), "…" shown at once, recognitions under 1.5 s of audio ignored, `OpenInputSourceSettings` and a settings button. Tasks 12–14 in `tasks/todo.md`; no new dependencies.

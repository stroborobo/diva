# Tasks: Diva 0.1.0

## Phase 1: Foundation

- [x] **1. Package skeleton and bundle build**
  - Accept: `make build` makes `build/Diva.app` containing `Contents/Resources/DivaIME.app`, both signed; `LSUIElement` set for Diva; entry point is a plain `main()` in each target.
  - Verify: `make build`; `codesign --verify --deep build/Diva.app`.
  - Files: `Package.swift`, `Makefile`, `Sources/*/main.swift`, two `Info.plist`. Scope M.
- [ ] **2. Hotkey probe → real hotkey** (built; needs a check on the real UI, see the report) (Q2)
  - Accept: ⇧F12 starts/stops via Carbon; a synthetic CGEvent press from a process with Accessibility fires it (probe result recorded in `probe/README.md`); no permission prompt.
  - Verify: `probe/hotkey-synthetic` rerun; unit test of the toggle (Start vs Stop) in DivaCore.
  - Files: `probe/hotkey-synthetic/`, `Sources/Diva/Hotkey.swift`. Scope S.
- [ ] **3. IME + IPC + install/register** (built; needs a check on the real UI, see the report)
  - Accept: `make install` puts `Diva.app` in /Applications; at start Diva copies the IME to `~/Library/Input Methods` if missing/older, registers and tries to enable it; the app can send marked text and a commit to a focused TextEdit field and the IME reports "lost field" back; round trip measured in `probe/`.
  - Verify: manual in TextEdit; log of round-trip times.
  - Files: `Sources/DivaIME/*`, `Sources/Diva/InputSource.swift`, `Sources/DivaCore/Wire.swift`. Scope M.

### Checkpoint 1
- [ ] builds, signed; marked text from the app lands in TextEdit; hotkey probe answered (else Question).

## Phase 2: Dictation core

- [x] **4. DivaCore state machine (test-first)**
  - Accept: all spec rules for dictation (starting/listening/committing, refusal reasons, FocusLeaves, quitting flag, DictationCommits order: commit → restore source → Return) as pure functions with tests, including: confirmed that doesn't extend committed commits nothing; hotkey while starting/committing ignored.
  - Verify: `swift test`.
  - Files: `Sources/DivaCore/*`, `Tests/DivaCoreTests/*`. Scope M.
- [x] **5. Recognizer: microphone → confirmed/volatile** (own windowing; verified on a WAV, microphone path by hand)
  - Accept: `SlidingWindowAsrManager` streams the mic; `TextRecognized` events carry confirmed+volatile; `finish()` gives the final rest; reset per dictation; first volatile text ≤ ~1 s after start (measured).
  - Verify: replay a WAV from `testdata/` through it and assert the events; live check by hand.
  - Files: `Sources/Diva/Recognizer.swift`, `Tests`. Scope M.
- [ ] **6. Dictation end to end (no Return yet)** (built; needs a check on the real UI, see the report)
  - Accept: hotkey → source switches to Diva → marked text follows speech → hotkey → rest committed → previous source restored (yardstick 4); text lands in the field it started in.
  - Verify: manual in TextEdit; log shows event order.
  - Files: `Sources/Diva/Dictation.swift`. Scope M.

### Checkpoint 2
- [ ] English sentence dictated in TextEdit, corrects itself, commit works, layout restored. Review with Bo.

## Phase 3: Profiles, permissions, UI

- [x] **7. Profile store** — strict JSON, atomic write, unknown key = visible error; tests.
  - Files: `Sources/DivaCore/Profiles.swift`, tests. Scope S.
- [ ] **8. Return keys and field check** (built; needs a check on the real UI, see the report) (Q1)
  - Accept: Return before start via CGEvent, then after `field_check_after` (150 ms) a field check; none → warning tone, no Return after; Return after commit; Return even for empty text; Accessibility is required only for profiles with Return.
  - Verify: unit tests for the rule paths; manual in a profile'd app.
  - Files: `Sources/Diva/Keys.swift`, `Sources/Diva/FieldCheck.swift`. Scope M.
- [ ] **9. Menu and settings window** (built; needs a check on the real UI, see the report)
  - Accept: menu lines exactly as spec (model fehlt/lädt/…, Mikrofon, Bedienungshilfen, Eingabequelle), "Einstellungen …", "Beenden"; settings with buttons (Herunterladen, Erneut versuchen, Freigeben, Systemeinstellungen öffnen), profile rows with Return vorher/nachher, language menu, "+" (running apps with Dock icon, "Keine weiteren Apps offen") and "–"; permissions re-checked when the window comes to front and on every hotkey; settings shown at start if something is missing; Diva downloads nothing on its own.
  - Verify: manual; state→lines mapping unit tested.
  - Files: `Sources/Diva/Menu.swift`, `Settings.swift`. Scope M.
- [ ] **10. Quit and focus loss** (built; needs a check on the real UI, see the report)
  - Accept: quit while committing waits, while starting drops; FocusLeft commits marked text, restores source, no Return; after quit no model/mic/icon/hotkey.
  - Verify: core tests; manual.
  - Files: `Sources/Diva/*`. Scope S.

### Checkpoint 3
- [ ] all rules reachable; Bo's manual WoW test (Telekin) is not possible in this run and is listed in the report.

## Phase 4: Done

- [ ] **11. Perf, install, README, report** (built; needs a check on the real UI, see the report)
  - Accept: 3-minute German dictation has constant latency (logged); `make install` works from clean; README states spec commit and Entscheidungen; report committed.
  - Verify: log numbers; `make install`.

## Phase 5: Spec snapshot 05b5441 (second implement run)

- [x] **12. Core: field check after the switch, "…" placeholder, first_text_after_audio, input source settings** — tests added (30 pass).
- [x] **13. App: switch at start, field check polls 300 ms, audio_heard from the recognizer, keyboard settings button.**
- [ ] **14. Hand check on the real UI** (see the report; Bo's request: no UI launches in this run).

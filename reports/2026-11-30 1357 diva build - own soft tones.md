---
type: report
description: "Start, end and an unexpected end now play Diva's own soft synthesized tones instead of the loud system sounds Pop, Glass and Sosumi."
created: 2026-11-30T13:57:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 3ee3b708e575ffd7e2c66fee6ec6e94795664a3d
agent: claude/claude-sonnet-5-5
---

# Result

Start, end and aborted tones are now Diva's own, synthesized from the spec 0.4.1 table; command (Tink) and warning (Basso/Funk) stay system sounds. Commit `fde3c15`. `make test` (147 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not listened to.

- `Sources/DivaCore/Tones.swift`: `ToneSynth.samples` / `ToneSynth.wav` (pure, Foundation only): sine at the base frequency plus partials (level and extra decay per ms), raised-cosine attack, linear dB decay (with hold for aborted), ends at -50 dB, scaled to the peak share (0.30, 0.30, 0.17).
- `Sources/Diva/Controller.swift` and `Sources/DivaIME/main.swift` play the WAV through `NSSound(data:)` (the input method's orphan end plays the aborted tone).
- `Tests/DivaCoreTests/TonesTests.swift`: peaks, durations, silent start and end, WAV size; command and warning are not synthesized.
- Versions 0.4.1 in both Info.plists; README section "Tones".

# Spec proposals

None.

# Questions

None.

# Worth checking

- By ear: loudness and character of the three tones. The numbers are the spec's; the code follows them literally, so a difference to the variants chosen on 30 November points at my reading of the table.
- Decision (open): the decay clock starts after the attack, the partials' extra decay from the first sample, as the spec words it. Level is the peak of the sum after all shaping, not of the base alone.
- Decision (open): 44.1 kHz, 16-bit mono WAV, played with `NSSound`; a tone still playing when the next starts is cut (one sound kept per process).
- Playback itself (NSSound with in-memory WAV) is only built, not run.

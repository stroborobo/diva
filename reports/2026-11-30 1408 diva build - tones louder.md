---
type: report
description: "Diva's own start, end and aborted tones are about 2.5 dB louder (peaks 0.40, 0.40, 0.23 of full scale)."
created: 2026-11-30T14:08:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: ac5c4ddc43133bba9d29e1bd0e80dc9a0220ca75
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.2 raises the tone peaks; built that way: start and end 0.40, aborted 0.23 (were 0.30, 0.30, 0.17). Nothing else in the tone table changed. `make test` (147 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not listened to.

- `Sources/DivaCore/Tones.swift`: the three peak values; `TonesTests` expects them.
- Versions 0.4.2 in both Info.plists; README status line.

# Spec proposals

None.

# Questions

None.

# Worth checking

- By ear: the new loudness.

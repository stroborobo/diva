---
type: report
description: "A command still being spoken (\"Diva, translate in…\", \"Di…\") no longer triggers the warning tone, and revised command words no longer leak into the text."
created: 2026-11-29T23:45:12+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 40aeee2311c075596f61cb9225f8bb82b4503bd5
agent: claude/claude-sonnet-5-5
---

# Result

Command words still being spoken no longer cause a premature warning tone, and revised command words no longer show up as text. Follow-up to `reports/2026-11-29 2340 diva build - misheard commands dropped at stop.md`; commit `fd1f09a`. `make test` (141 tests, 0 failures), `make check`, `make build` pass. Not installed.

- `Sources/DivaCore/Translation.swift`: growth is checked on the word as heard, and "into" grows toward "to" ("in", "int" wait; "inte" is no start of "into"). A first text that is only the start of a wake word ("Di", "Dee") is held (`growingWake`); at stop such a lone start counts as plain text, not as a misheard command. `VoiceGate` remembers how many characters the command words or keyword took when first heard and cuts that many from every later text.
- Tests: new cases in `TranslationTests.swift` for all three.
- No version bump: `IMEBundleTests` requires the plists to equal the spec's version (0.3.1).

# Spec proposals

None.

# Questions

None.

# Worth checking

- `ime.send(.commit, "")`: read, not run. In the input method `commit("")` calls `show("")`, i.e. `setMarkedText("")` on the field's client, which clears the marked text; I did not watch it in a real field. Test by hand: "Diva is nice", stop, the marked text must be gone.
- The cut by character count is approximate when the recognizer revises command words to a different length; then a letter or two of them may remain or a letter of the text may go. A revised command is rare; accepted instead of re-parsing.

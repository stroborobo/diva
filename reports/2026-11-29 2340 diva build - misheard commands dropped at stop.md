---
type: report
description: "A dictation that starts with \"Diva\" but is no command shows everything marked with the warning tone and is dropped at stop instead of typed into the field."
created: 2026-11-29T23:40:45+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 40aeee2311c075596f61cb9225f8bb82b4503bd5
agent: claude/claude-sonnet-5-5
---

# Result

A misheard command ("Diva, …" that is none) plays the warning tone, shows everything heard marked, commits nothing and drops the text at stop; the profile's key after commit is still pressed. Built from spec 0.3.1, commit `d413a01`.

`make test` (138 tests, 0 failures), `make check` and `make build` pass. Not installed, not tried with a microphone.

- `Sources/DivaCore/Rules.swift`: `Dictation.rejected`; `voiceCommandNotUnderstood` sets it (and ends translation of that dictation), shows all text marked, focus loss does not commit it, `finalTextRecognized` of a rejected dictation emits the new effect `markedTextRemoved`, restores the source and presses the key.
- `Sources/Diva/Controller.swift`: `markedTextRemoved` sends an empty commit to the input method.
- The command-while-committing rules and the check of the final text at stop were already built in 0.3.0 and now match the spec. Version 0.3.1 in the Info.plists, README updated.
- Tests: two new in `TranslationTests.swift`.

# Spec proposals

None.

# Questions

None.

# Worth checking

- By hand: say "Diva is nice" (warning tone, text stays marked, gone after stop, Return pressed in WoW), then "Diva, translate to French" again in the same field.
- Decision (open): `markedTextRemoved` is an empty commit (replaces the marked text with nothing), the same wire message as a commit.

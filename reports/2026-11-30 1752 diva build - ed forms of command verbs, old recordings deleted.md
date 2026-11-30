---
type: report
description: "Every command verb also counts in its -ed form (switched, turned, kept, started, enabled, disabled, stopped, translated); recordings older than 30 days are deleted."
created: 2026-11-30T17:52:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6e937e69e5ba4a8eae9e4db22c76fc09560d4e92
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.8 built. `make test` (184 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live. Versions 0.4.8.

1. Past tense of command verbs (`Sources/DivaCore/Translation.swift`). One table `VoiceCommand.verbs` lists each verb of a command with its -ed form: translate/translated, stop/stopped, switch/switched, turn/turned, keep/kept, start/started, enable/enabled, disable/disabled. Each past form is an alias of its verb (token normalisation, also while the word is still growing), so every pattern accepts it; the earlier single alias "stopped" and the explicit "translated" are covered by it. No word list for the recognizer. Tests: each verb in a command ("Diva switched to French", "turned translation off", "turned off translation", "kept translating to French", started, enabled, disabled, stopped), and a half-spoken past form still grows.
2. Recordings older than 30 days are deleted (`Recording.expired`, DivaCore; `Controller.deleteOldRecordings`). The file name's date decides (not file dates), only `.wav` and `.txt` with a stem like `2026-11-19 101530`; other files are never touched. It runs at the start and after each kept recording, and writes one log line with the count. It also runs when `keepRecordings` is off. Test: 30-day limit, other names and extensions are kept.
3. Notes from the concept session: "of" as "off" and "Die war"/"Die Word" were in 0.4.7 already.

# Spec proposals

None.

# Questions

None.

# Worth checking

- Decision (open): the verb table is closed: only the eight verbs of the current patterns. A new command verb needs an entry in `verbs`. "always" and "from now on" have no -ed form.
- Decision (open): a past form counts everywhere a verb stands, so "Diva turned translation on" works as "turn translation on"; "Diva kept …" as "keep …".
- Risk: deletion is permanent. The oldest kept recordings are from 19 November, so nothing is deleted before 19 December; from then on recordings go 30 days after their name's date. A recording needed longer must be copied elsewhere.
- Reports 0.4.6 and 0.4.7 carry the file time 1745 and created 17:45:00, which was not the real time; they are final and are not changed.
- Input method and app must be the same build.

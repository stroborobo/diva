---
type: report
description: "A wake form at the start is a failed command only with a core word in a short text, otherwise the text stays; an early insertion no longer doubles text, an empty field gets no leading space, tones no longer cut each other."
created: 2026-11-30T18:25:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 1bc5dce5c4fe6a8628c55ec6f181d8e972bcd95e
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.9 built plus the three review findings (b715309..HEAD). `make test` (191 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live. Versions 0.4.9.

1. Failed command only with a core word (`Translation.swift`). A text that starts with a wake form (one word, or "Die war"/"Die Word") and is no known command is `notUnderstood` (warning, rejected) only when it holds a core word (a word starting with "translat", or a language name) after the wake form and has at most 6 words (the wake form counts as one). Otherwise it is `notCommand`: ordinary text, wake form included, nothing stripped. This replaces the old rule "a two-word form counts only when a command follows". While the text could still grow into a command, or its last word could still become a core word ("translat", "Fren"), the gate holds as for a command; at stop the final text decides (`VoiceCommand.failsAtStop`). Tests: "Diva is great", "Diva, dance", "Die war gut", "Diver is a bird" are text; "Diva, translate to Klingon" fails; six words are short, seven are not; a gate keeps an ordinary text whole.
2. EarlyCommit doubling (finding 1). Cause as the review says: after the request inserted the whole marked text, a mid-dictation commit of only the first confirmed words did not start with it, so it was inserted whole and the memory reset. `EarlyCommit` now keeps `pending`, the part of the early insertion the app has not committed yet. A commit that covers only its start inserts nothing and leaves the rest pending; one beyond it inserts only the extra; a mark shows only what goes beyond it. Tests: the review's sequence ("foo bar" inserted, "foo" confirmed, mark "bar", mark "bar baz", stop) gives "foo bar baz"; confirms "a", "b", then "c d" at the stop. Limit unchanged: a revised text (not starting with what was inserted) is inserted whole and the earlier insertion stays, so a duplicate is still possible there.
3. Leading space in an empty field (finding 2). `LeadingSpace.Before` is now `character`, `startOfField` (position 0 reported: no space, the memory of the last commit is not used) or `unknown` (no position or no text for it: the memory decides). The input method logs which one: "before the cursor: …", "start of the field (position 0 reported), no space" or "nothing reported, using the last text Diva committed there". Test: after a commit, an empty field at position 0 gets no space. Open: Bo's log line "nothing reported" today means the client gave no position or no text, not position 0; if Claude's empty field answers that way, the fix does not reach it and the fallback still adds a space there.
4. Tones (finding 3). `playTone` keeps each `NSSound` in a list until its duration plus 0.2 s has passed; before, a second tone replaced the one `playing` reference and released the first. Not heard live.

# Spec proposals

None.

# Questions

## "Die Virtual Translation of the F."
From: the spec's new paragraph before the failed command. It names this text (30 November) as a failed command. With "of" as "off" (also in the spec) "Translation of" is a command, and "Die Virtual" is no wake form, so the build treats it as plain text. If it should fail, name "Virtual" as a form of "Die …" or drop the example.
- [ ] A: add "virtual" to the two-word forms (then the text is the command "off" with the rest "the F.")
- [ ] B: drop the example from the spec

# Worth checking

- Decision (open): the wait while a failed command could still grow is as narrow as I could read it: only a command prefix or a last word that is a start of a core word. "Diver turn" (no core word) is held until the next word, shown as text at stop.
- Decision (open): a wake form with a core word in the first six words is rejected whole, so "Die war French" is a failed command, while "Diver, the translation was in French and then some" (more than 6 words) is text. German language names (Französisch) are not core words.
- By hand: Claude field after sending, dictate: no leading space, and the log line says which case it was. Dictate, Cmd-Tab mid-dictation: no doubled words after the return.
- Input method and app must be the same build.

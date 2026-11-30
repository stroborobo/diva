---
type: report
description: "A dictation starts with one space after a non-space character, \"stopped\" counts as \"stop\", \"Die war\" and \"Die Word\" wake Diva when a command follows, and \"of\" counts as \"off\"."
created: 2026-11-30T17:45:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 1934b3360fe916c4942710064d2044c2dfbc2177
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.7 built. `make test` (181 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live. Versions 0.4.7.

1. Leading space. `LeadingSpace` (DivaCore, `FieldTracker.swift`) decides once per dictation, at the first committable text: a space is put in front when the character before the cursor is not whitespace, but not before text that starts with whitespace or punctuation. The input method asks the client (`attributedSubstring` before the marked range, else before the selection) and logs "before the cursor: …". When the client answers nothing, the fallback is the last character Diva itself committed into the same field (per controller id). Placeholders get no space. Limits: the fallback is stale when the user edits the field in between; an empty client answer counts as unknown, so it also uses the fallback; whether the Claude app (Electron) answers is unknown, the log line shows it. Needs a hand test.
2. "stopped" is an alias of "stop". 3. "Die war" and "Die Word" are two-word wake forms, only when a command follows ("Die war stop" is a command, "Die war gut" stays text). "Diver" was there since 0.4.5.
4. Wake-form scan of the 917 kept recordings. Forms at the start of command dictations: "Diva" (most), "Diver" (3×), "Die Word" (30 Nov 164926), "Die war" (164934). No others. The recognizer also wrote "Translation of" for "off" (142053, 142113, 142430); I added the alias "of" → "off".

## Replay of the 0.4.6 seam rule (18 long recordings, real model)

- Old rule (same text and start soon after the last confirmed word) against new rule (start at or after the seam), both through `probe/windowed`.
- Real time is not reproducible: the same build gives different final texts on different runs, because decode timing decides the windows. With the runs in parallel (36 at once) the decodes were slow and the windows differ more. So final-text differences between old and new (15 of 18) are mostly noise, not the rule. The seam positions differ in 10 of 18 for the same reason.
- Doubled words (check by ear): new rule "und und" in 172652 ("Groß und und Staben", real-time and fast runs; the old rule showed none, but this may be the recognizer's own text); "the the" (215041) and "vielleicht Vielleicht" (231753) appear with both rules, so they are not from the new rule. No lost real word was found, but with noisy runs I cannot exclude one.
- Fast mode (`windowed --fast`, simulated clock, committed in `probe/`): does not match real time. Real vs fast, same build: final text differs in 17 (old) and 18 (new) of 18; window count in 16 and 17 of 18. Old vs new in fast mode differs less in windows (9 of 18), but fast mode itself is not faithful. Per the rule, real time stays the reference and no before/after make target was built.
- Conclusion: the replay cannot show the rule's effect with this model; a fair test needs the real app's decode timing or one recording replayed several times per build (not done).

# Spec proposals

## "of" as a form of "off"
- Where: voice command words (on/off aliases)
- Proposal: name "of" as a form of "off" next to "aus" and "auf"; and "Die war", "Die Word" next to "Diver" as wake forms.
- Reason: found in the recordings of 30 November ("Translation of").

# Questions

None.

# Worth checking

- By hand: dictate twice into one Claude field (second dictation after non-space text): one space in between, none after a space or at an empty field; read "before the cursor:" in `~/Library/Logs/Diva.log` to see whether Electron answers.
- Decision (open): the fallback uses the last committed character even when the client says nothing, which can add a space to a field the user cleared in between.
- Decision (open): "of" is an alias for every command slot, so "translation of" is "off"; a sentence "Translation of …" without wake word is not affected.
- Input method and app must be the same build.

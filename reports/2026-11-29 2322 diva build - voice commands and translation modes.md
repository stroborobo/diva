---
type: report
description: "\"Diva, translate to French\", \"always translate to …\", \"translation on/off\" work as voice commands; translation modes are per app and live in memory."
created: 2026-11-29T23:22:32+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 8cf2cca884f015951f10a5114039a6c542b2f014
agent: claude/claude-sonnet-5-5
---

# Result

Saying "Diva, translate to French" first in a dictation translates it; "Diva, always translate to French" sets a mode for the app, "Diva, translation on" switches the app to keyword mode ("Spanish, …"), "Diva, translation off" ends the mode. Built from spec 0.3.0, commit `e866d94`.

`make test` (136 tests, 0 failures), `make check` and `make build` pass. Not installed, and not tried with a real microphone or the real framework: live behaviour is on Bo's test list.

- `Sources/DivaCore/Translation.swift`: `VoiceCommand` (grammar with the examples of the spec, "into"="to", "please" dropped, a still-growing start such as "Diva, trans" waits), `VoiceGate` (the recognition layer: checks only the first shown text, holds recognitions back until it can be checked, strips the command words from every later recognition, final text decides at stop), `Languages` (19 English names to framework codes), `TranslationMode`, `TranslationQueue`.
- `Sources/DivaCore/Rules.swift`: modes per app in `AppState`, `translateTo` from the mode at start, `voiceCommandHeard`, `voiceCommandNotUnderstood`, `translationKeywordHeard(language:)`, `commandTonePlayed` (system sound "Tink"), placeholder "FR …" while translating and "TR …" in keyword mode before the first text; `d.marked` stays "…". `translation_target` config is gone.
- `Sources/Diva/Controller.swift`: sends the events from the gate; an unknown "Diva …" plays the warning tone and shows the text as heard.
- Version 0.3.0 in both Info.plists, README updated.

# Spec proposals

## Commands in a dictation too short for the first-text check
- Where: `Diva - Spec.allium`, voice commands rules (`requires: d.status = listening`)
- Proposal: say that a dictation with less than first_text_after_speech of speech is checked once at stop, and that the command rules also hold while committing.
- Reason: "Diva, translation off" takes about 1 s; without this it would be typed into the field as text.

## Wake word forms
- Where: voice commands, "the wake word also matches what the recognizer makes of it"
- Proposal: list the forms in the spec once collected.
- Reason: the build matches diva, deva, diwa, diba, dewa, deewa, dieva (a guess; no recordings of the real forms were collected).

# Questions

None.

# Worth checking

- By hand: "Diva, translate to French. Guten Tag" in a field; "Diva, always translate to Spanish" then a plain dictation in the same app and in another app; "Diva, translation on", then "French, hallo"; "Diva, translation off"; "Diva is nice" (warning tone, text shown as heard); a command-only dictation in WoW (empty commit, Return).
- Decision (open point): commands and the keyword are also accepted while committing, so the final text decides when no first text was checked (spec proposal above).
- Decision: until a first text can be checked (1.5 s of speech) nothing is shown, also in a mode; the field shows the placeholder only. A plain first sentence therefore appears with the same delay as before.
- Decision: a language name that my table does not contain (Apple supports a few more, e.g. Traditional Chinese variants, Hindi names are in) counts as not understood; "Chinese" maps to zh-Hans.
- Decision: a trailing "please" right after the command belongs to it; "translate" also matches "translating", "translation", "translates".
- A mode stays when a live translation fails (the tone plays on every failing dictation of that app).

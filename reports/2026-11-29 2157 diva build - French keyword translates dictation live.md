---
type: report
description: "Saying \"French\" (or \"Französisch\") first in a dictation now translates it live into French on the Mac; the translation is committed at stop."
created: 2026-11-29T21:57:06+01:00
via: autoforge
project: diva
operation: implement
spec-commit: bcd77780bbcb99b9193ee75842f48d39fed6a7b7
agent: claude/claude-sonnet-5-5
---

# Result

Saying "French" or "Französisch" first in a dictation translates it live into French (Apple's on-device Translation framework); the keyword is dropped.

Built from spec 0.2.0, commit `eff853b`. `make test` (124 tests, 0 failures), `make check` and `make build` pass. Not installed and not tried with a real microphone: `make install` was not run (it kills and restarts the running Diva), so the live behaviour is on Bo's test list.

- `Sources/DivaCore/Translation.swift`: `KeywordGate`, the recognition-layer check of the first shown text (whole word, any case, punctuation after it allowed), and strips the keyword from every later recognition.
- `Sources/DivaCore/Rules.swift`: `translateTo`, events `translationKeywordHeard`, `translationReady`, `finalTranslationReady`, `translationFailed`, effect `translationRequested`; nothing is committed while translating; failure plays the tone and continues untranslated.
- `Sources/Diva/Translator.swift`: `TranslationSession(installedSource:target:)` with the source language from `NLLanguageRecognizer`; no SwiftUI view needed (`probe/translation`).
- `Sources/Diva/Controller.swift`: one live translation at a time, newest text waits; at stop the whole final text is translated once more; stale results of earlier dictations dropped.
- Tests: `Tests/DivaCoreTests/TranslationTests.swift`. Version bumped to 0.2.0 in both Info.plists, README updated.
- Needs French and the spoken language installed in System Settings → General → Language & Region → Translation Languages (checked on this Mac: fr and de installed; probe translated "Hallo Welt…" in 0.1-0.5 s per call).

# Spec proposals

## Source language for the translation
- Where: `Diva - Spec.allium`, translation rules, "the translation detects it"
- Proposal: say that the source language is detected from the text, and that a language whose data is not installed counts as TranslationFailed.
- Reason: the framework's offline session needs a source language and an installed pair; the keyword-only and very short texts detect poorly ("Guten Tag" → "bonjour").

# Questions

None.

# Worth checking

- Test by hand: dictate "French, guten Tag zusammen" in a field; expect marked French text, committed at stop. Also with a profile key after commit.
- Source language is detected with `NLLanguageRecognizer` on each request (open point in the spec); text already detected as French stays unchanged.
- After a failed live translation the next recognition shows the text untranslated; if nobody speaks, the marked text stays as it was until stop (open decision, smallest scope).
- Keyword shown only as one word in the first text: translation shows "…" until more is said.
- A recognizer that revises the first words so the keyword vanishes later is translated as-is (keyword not stripped again).

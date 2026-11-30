---
type: report
description: "The command and warning tones are Diva's own too (rising C-E-G; warning sounds like the unexpected-end tone), a press without speech commits nothing, and a lost focus now leaves the marked text committed in the original field."
created: 2026-11-30T15:20:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 769f3a6408f6f91b53e5a6e7a5447698345ceb2e
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.4 built plus the two bugs from the 0.4.3 retest. `make test` (157 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live; the focus fix depends on how Electron reacts and can only be confirmed by hand.

- Tones (`Sources/DivaCore/Tones.swift`): a tone is now a sum of notes. `command` is three overlapping notes (523 Hz at 0 ms, 659 Hz at 70 ms, both 0.4 dB/ms; 784 Hz at 140 ms, 0.18 dB/ms), peak 0.40. `warning` uses the aborted recipe. No system sounds remain (Tink, Basso, Funk gone); `ToneSynth.samples/wav` no longer return optionals.
- No speech, no text (`Speech.flush`): the unrated tail at stop (under one chunk, 0.2 s in the log) went to the recognizer as if it were speech and became "Thank you.". It is now passed on only when speech chunks came before it. This is the existing speech detection, no word list. Cost: a lone word shorter than one chunk (about 0.26 s) with no earlier speech chunk is dropped.
- Focus loss, root cause: when the Claude app (Electron) loses the focus it calls `commitComposition` and drops the marked text it still holds. Diva only logged the request and committed 200 ms later (the focus decision waits `toggleWindow` + 10 ms, because a client bounce looks the same at first: 14:42:25.423 request and detach, .462 Finder attached, .629 commit), so the text stayed marked in the background field. Fix: `EarlyCommit` (DivaCore). The input method inserts the committable marked text at the request, when the request comes from the dictation's client. At the later commit and at further marks it leaves out what is inserted already, so the focus-loss commit adds nothing and a bounce that keeps dictating does not duplicate text.
- Tests: tone peaks, durations and warning equals aborted; speech-less flush; `EarlyCommitTests` replay the 14:42:25 sequence (request, then the focus-loss commit of the same text adds nothing), the bounce case, repeated requests and revised text. Versions 0.4.4, README.

# Spec proposals

None.

# Questions

None.

# Worth checking

- By hand: dictate in the Claude app, click into Finder: the text must end up committed in the Claude field, aborted tone, no text in Finder. Then dictate again at once: the first ⇧F12 was refused with noTextField after the earlier case (14:42:31); I assume the leftover marked text caused that, did not reproduce it, and made no change for it.
- Risk of the early insert (decision, open): a client that asks to commit while the dictation goes on gets the marked text committed then; later marks continue after it. For a revised recognition the earlier text stays and the new text is added whole, so a duplicate is possible. WoW's request when its chat opens carries no committable text in practice (placeholder only).
- Input method and app must be the same build.
- By ear: the command tone (C-E-G) and that the warning now sounds like the unexpected-end tone.

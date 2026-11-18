---
type: report
description: "Diva follows the new spec snapshot: switch to the input source at start, a '…' while listening, first text only after 1.5 s of audio, a button for the input source setting; still not tried on the real UI."
created: 2026-11-18T22:50:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 05b544125649ae46c3c7996f53fe4ac5e729048f
agent: claude/claude-sonnet-5-5
---

# Result

Follow-up run to `reports/2026-11-18 2225 diva build - dictation app built, hand checks open.md`: Diva now matches spec snapshot 05b5441. Per Bo's request nothing with a UI was launched and no input source was changed, so the hand checks of the earlier report (steps 1–10 there) all still stand.

What changed (`swift test`: 30 pass, `make build` signs and verifies):
- The switch to Diva's input source now happens at the start of a dictation, then the field check polls up to 300 ms for the input method to attach; "no field" and "quit while starting" restore the source (`Rules.swift`, `Controller.swift`).
- "…" is shown as marked text as soon as a field is found; recognitions with under 1.5 s of audio are ignored (`audio_heard` comes from the recognizer's sample count).
- `OpenInputSourceSettings`: settings window says plainly to add "Diva" under Keyboard → Text Input → Input Sources, with the button "Tastatur-Einstellungen öffnen"; the menu line stays "Eingabequelle fehlt".
- README records the new spec commit; `tasks/todo.md` has tasks 12–14.

The two spec updates required by the first report are in the spec now (own windowing, no programmatic enabling), so the first report's Spec proposals are closed, except as noted below.

# Spec proposals

## FocusLeft before the first text would commit "…"
- Where: FocusLeavesField (`TextCommittedIntoField(d, d.marked)`) together with FieldFound (`d.marked = "…"`).
- Proposal: say that the "…" is a placeholder and is not committed (or commit `d.marked` only when it came from the recognizer).
- Reason: read literally, leaving the field right after the start would write a "…" into the field, which is text the user never dictated.

# Questions

## The two open questions of the first report stand
From: first report, Questions. Whether Telekin's synthetic ⇧F12 fires the Carbon hotkey, and whether WoW's chat field attaches the input method (the field check now depends on it). Both are hand checks 6 and 7 of the first report.
- [ ] A: answered by Bo's hand check.

# Worth checking

- Deviation: the "…" placeholder is not committed on FocusLeft (see Spec proposals); decided per Decision rules level 2 (visibly wrong text in the field), covered by a test.
- `DictationCommits` when nothing was recognized: the "…" is replaced by the empty commit (the input method clears the marked text); untested on a real field.
- Order at start: Return before start is pressed first, then the field check is scheduled, then Diva switches input source, as the spec lists them. The switch therefore happens before the 150 ms wait ends.
- Not done: no real UI, microphone, hotkey or WoW test (Bo's request); see the first report's hand checks.

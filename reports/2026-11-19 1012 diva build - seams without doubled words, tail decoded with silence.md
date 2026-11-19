---
type: report
description: "Fix run: dictated text no longer doubles a word or starts a capitalized \"sentence\" at the window seams, no phrase is lost when one decode skips it, and the last words before the stop are decoded with silence after them; each dictation logs windows, audio seconds and the final rest's length."
created: 2026-11-19T10:12:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-opus-5-5
---

# Result

Dictated text no longer repeats a word or writes a capital after a window seam. A phrase the recognizer skips once is no longer lost, and the words right before ⇧F12 get a dedicated final decode.

This is a follow-up of `reports/2026-11-19 0015 diva build - Return sent without held Shift, WoW press fully logged.md`, after Bo's dictation into the Claude app.
- Commit `f71d825`.
- `swift test`: 51 XCTest tests and 1 Swift Testing test pass. 8 of them are new windowing tests.
- `make check-recognition` with the real model:
  - 15 runs of the final version, 14 clean;
  - none of the 15 doubled or lost a word, and every one kept the last words;
  - one run capitalized "Gerade" (see *Worth checking*).
- `make install` ran at 10:11. The log shows the input method answering.
- Not tested: dictation through the microphone. This run only tested speech files (no windows, no input source switching).

## 1. Doubled words and capitals at seams (tested)
- **Cause:**
  - `Sources/Diva/Recognizer.swift` confirmed words once the segment reached 8 s, then dropped the audio up to the end of the last confirmed word.
  - The next segment started cold at that point. The recognizer read it as a sentence start, hence the capital: "Vielleicht", "Wie", "Komisch".
  - Its end times are early. The model reports times in 0.08 s frames, a word's end is the next word's start, and a re-decode moves words up to 0.16 s later. So the tail of the last confirmed word was heard again: "Mache Mache", "mit Mit", "Das Das".
- **Reproduced:**
  - German speech from `say -v Anna` (33 s, ending "komisch, komisch") went through the old windowing, fed in real time.
  - Result: "aber wir Wir sitzen", plus capitals at every seam ("Gerade", "Ist", "Damit", "Als", "Schreiben").
- **Fix:** the windowing now lives in `DivaCore.Windowing` (`Sources/DivaCore/Segmenter.swift`). The app and the check use the same code.
  - The segment keeps 2 s of already confirmed audio before each seam, and decodes it again as context. The new words are read as the middle of a sentence. Words whose middle lies in the context are dropped as already written.
  - The seam lies halfway between the last confirmed word and the next one. A seam right at the word's end doubled words in 5 of 6 runs.
  - A first new word equal to the last confirmed word, starting within 0.2 s of its end, is the same word heard again and is dropped.

## 2. Lost tail (cause inferred, fix tested in part)
- **Not reproduced:**
  - In every check run, the last words were present, including runs where the audio stopped right after the last word.
  - The same held without silence after it (`--no-pad`).
- **What I found instead:** now and then a single decode skips a whole phrase, sometimes two decodes in a row. Seen in the check:
  - the segment holds "ich noch ein bisschen weiter … Heute ist das";
  - one decode returns only "Heute ist das ein bisschen ver".
  - If such a decode confirms words, the skipped audio is dropped and lost. That happened in 2 of 6 runs after the context fix.
  - At the stop, a final decode that skips the end would lose the tail the same way. That is the most likely cause of Bo's lost "komisch komisch" (inferred).
- **Fixes:**
  - Words are confirmed only when two decodes in a row agree on them.
  - No word is confirmed from a decode with more than 2 words fewer than the most since the last cut (the audio only grows, so the words should too).
  - At ⇧F12, Diva keeps the microphone open 200 ms longer, for the audio still in flight (the tap delivers blocks of about 0.1 s).
  - The rest is then decoded twice, with 1 s and with 1.5 s of silence after it. The decode with the most new words becomes the final rest; if both have fewer words than the text marked so far, the marked text stays. A silence of the same length after the last word also lets the recognizer finish it.
- **Possible other cause (guess):** recognizers tend to merge a word said twice in a row. The check's "komisch, komisch" has a comma pause, and it stayed in every run. Bo's unpaused repeat was not tested.

## Log per dictation
- One line at the end of each dictation, with no dictated text: `dictation done: N windows, X s audio, final decode ok|failed or too short, final rest N characters (M words)`.
- It also flags a final text that does not extend the committed text, which would drop the rest.

## Headless checks
- `make check-recognition` (`probe/windowed`):
  - builds the speech file from `probe/windowed/audio/de-long.txt` with `say`;
  - feeds it in real time through `Windowing` with the real model;
  - stops right after the last spoken sample.
- It exits 1 on:
  - a doubled word the script doesn't double;
  - a capital mid-sentence for a word the script writes in lower case;
  - three or more script words in a row missing;
  - a missing ending.
- `SEAMS=1` prints the word times at every cut.
- Timing varies between runs, so one pass is evidence, not proof.
- Unit tests (`Tests/DivaCoreTests/WindowingTests.swift`) use a fake recognizer:
  - every word once and no capitals over many windows;
  - a decode that skips a phrase;
  - two decodes in a row that skip the same phrase;
  - the last confirmed word heard again at, or slightly after, the seam;
  - a word really said twice;
  - the final decode choices.
- The three loss and double rules each have a test that fails when the rule is removed (tested).
- `probe/README.md` lists each step with its real-audio numbers.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 10:11.
2. In TextEdit, press ⇧F12 and dictate German for about a minute, with a few short pauses.
3. End with a word said twice ("komisch komisch"), then press ⇧F12 right away.
4. Expected: no word doubled at a seam, no capital in the middle of a sentence, and the last two words in the text.
5. Send the `dictation done` line from `~/Library/Logs/Diva.log` along with the result. If the end is missing, the final rest's word count tells whether the recognizer dropped it or the text never reached the field.

# Spec proposals

None.

# Questions

None.

# Worth checking

- **A word said twice right at a seam (decided myself):** written once when the second one starts within 0.2 s of the first one's end. Without this rule, 1 in 12 runs doubled a word; I judged a rare lost repeat as the smaller harm. Repeats away from a seam are untouched.
- **Capital in 1 of 15 runs:** "Gerade" after "dupliziert". The model writes "dupliziert? Gerade," inside one segment too (seen in the seam dump), so this may be its own punctuation choice, not a seam. Not settled.
- **Numbers chosen myself:**
  - 2 s context;
  - 0.2 s shift, based on 0.16 s measured;
  - a tolerance of 2 words for a skipping decode;
  - 200 ms microphone wait;
  - 1 s and 1.5 s of final silence.
  They were tuned on one synthetic voice. Bo's real speech may need other values.
- **Cost:** each decode now also covers up to 2 s of context, about 25% more audio per step at 8 s. It measured 0.05–0.07 s per decode in the check. The stop takes about 0.3 s longer (the 200 ms wait plus one more decode).
- **Probe audio:** `make check-recognition` uses a TTS voice: clean audio and steady pace. Real microphone audio with noise and hesitations is not covered.

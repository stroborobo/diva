---
type: report
description: "Fix run: marked text no longer flickers on noise, no capital after pauses, the \"…\" shows whenever nothing is marked, first text waits for 1.5 s of speech, and a WoW profile option hands activation back to the game after the switch (off by default, on for the Wow profile, untested)."
created: 2026-11-19T11:12:09+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 14d873e
agent: claude/claude-opus-5-5
---

# Result

The marked text no longer flickers on noise or silence, and Bo's recordings show no capital after a pause any more. The "…" comes back whenever nothing is marked. The first text waits for 1.5 s of speech.

This is a follow-up of `reports/2026-11-19 1021 diva build - field tracked per dictation, recordings kept.md`, built on spec snapshot 14d873e.
- Commits `c4f5a2b`, `487a7e0`, `b3c4fcd`, `a0ea58b`.
- `swift test`: 77 XCTest tests and 1 Swift Testing test pass. 16 of them are new.
- `make check-recognition`: 3 of 3 runs clean.
- `make install` ran at 11:11. The log shows version 261119.1109 starting and the input method answering after 323 ms.
- Bo's `profiles.json`: `"reactivate_after_switch" : true` added to the "Wow" profile. The file is valid JSON; Diva reads it only at start, so the 11:11 restart loaded it. The log does not record profiles, so this is not checked.
- Not tested: dictation through the microphone, and the WoW option (not triggered, as asked).

## 1. Placeholder whenever nothing is marked (tested)
- TextHeard now shows `shown = volatile == "" ? "…" : volatile`, as in the spec. So the "…" comes back each time everything heard is committed.
- It is never committed. FocusLeavesField already skipped it, and a new test checks a focus loss right after it.

## 2. First text after 1.5 s of speech (tested headless)
- `speech_heard` is now the speech the VAD heard, not the audio since start. Silence and noise below the threshold don't count.
- `firstTextAfterSpeech = 1.5` in `Sources/DivaCore/Rules.swift`.

## 3 and 4. Capitals after pauses, flicker (tested on Bo's recordings)
**What changed:** `Sources/DivaCore/Hearing.swift`, driven alike by `Sources/Diva/Recognizer.swift` and `probe/windowed`. So `make replay` runs exactly what the app runs.
- **VAD (4b):** FluidAudio 0.18.3 ships one (`VadManager`, streaming, 256 ms chunks).
  - A chunk counts as speech from probability 0.5 on.
  - Long pauses are cut out before the recognizer hears them. 2 silence chunks after speech and 1 before it are kept, so at most 0.77 s of a pause remains.
  - A decode runs only when new speech arrived. Silence and noise trigger no decode.
  - This also feeds `speech_heard`.
- **Speech-based context (3):** because the recognizer only gets speech, the context kept before a seam is now about the last 3 s of speech (`Windowing.context` 2 → 3 s).
- **Seam lowercase rule (3):** `Windowing.lowered` in `Sources/DivaCore/Segmenter.swift`. The first word after a seam is set in lower case only when all of these hold:
  - the decode that cut wrote the same word in lower case;
  - this decode writes it with a capital;
  - the committed text doesn't end in `.?!:`.
  - A German noun keeps its capital, because the cut decode wrote it with one too. I found no case where this rule is unsafe. The limit is that it only works when the word after the seam was already heard at the cut.
- **Steady marked text (4a):** a change to the marked text shows only when `Steady.agreeing` = 3 decodes in a row agree on it (their common word prefix). Words already shown beyond that prefix stay until the decodes agree on something else. When words are confirmed, they leave the marked text at once.

**Numbers** (`make replay`, read-only from `~/Library/Application Support/Diva/Recordings/`, nothing copied).
- Flicker means a marked text shown again within 1 s of audio after it was replaced.
- "Seam capitals" are the first word after a cut with a capital while the word before ends no sentence. This count includes nouns, which are correct. "Wrong" lists the capitals that are not nouns or names.

| Recording | Run | Marked changes | Flicker | Seam capitals | Wrong |
|---|---|---|---|---|---|
| 102515 (189 s) | before, 3 runs | 904 / 1024 / 975 | 156 / 233 / 213 | 4 / 6 / 6 of 46–47 seams | "wenn Die", "Fragen Die", "neuer Das" |
| 102515 | after, 2 runs | 189 / 189 | 0 / 0 | 2 / 2 of 30 | none ("Vorschlägen", "Arten") |
| 102902 (81 s) | before, 3 runs | 454 / 429 / 480 | 81 / 61 / 99 | 2 / 3 / 3 of 20–21 | "ist, Die" |
| 102902 | after, 2 runs | 88 / 88 | 0 / 0 | 2 / 2 of 17 | none ("Änderung", "Wahl") |

- The first "before" run of 102515 printed only the count, not the words.
- The after runs give the same numbers each time, because decodes now follow the 256 ms speech chunks instead of the wall clock.
- **Final text, word for word against the old pipeline:**
  - no doubled words, and no word lost;
  - 102515: 332 words against 328, and 335 committed by the app then;
  - 102902: 169 against 170, and 172 then.
  - "für Diva" became "für die war" both before and after, so this is not new.
- **What got worse:** a few sentence ends at long pauses became commas, because the pause is cut out. Examples: "beenden. Müsste" → "beenden, müsste", "zurückgeht. Und" → "zurückgeht und". See *Questions*.
- **Which part fixed the capitals:** cutting the pauses out is enough for these recordings. I did not count how often the lowercase rule fired in the replays. Its unit tests show it works on its own.

## 5. WoW option C (built, not triggered)
- New optional profile key `reactivate_after_switch`. It is missing or false for every profile, and true only for Bo's "Wow" profile. It is not in the Settings window, only in `profiles.json`.
- After `TISSelectInputSource`, while the profile's app is still frontmost, `Controller.reactivateIfProfileAsks` runs:
  1. `NSApp.activate()`: Diva activates itself. It has no window, unless the settings window is open.
  2. Polls every 10 ms, up to 300 ms, until Diva is frontmost.
  3. `NSApp.yieldActivation(to:)` and `target.activate()`.
  4. Polls until the target is frontmost again.
  5. The field check starts after this.
- Log lines, each with the time since ⇧F12: `reactivate: activating Diva +N ms`, `reactivate: Diva frontmost +N ms; activating com.blizzard.worldofwarcraft`, `reactivate: … frontmost again +N ms (activate returned true)`. When the target is not frontmost: `reactivate: skipped`.

## 6. Refusal in the Claude app at 10:28:55 (read from the log, cause guessed)
- 10:28:24: the 189 s dictation ended by focus change. The Claude app asked the input method to commit, then detached and re-attached within 2 ms, as when a message is sent.
- 10:28:55: after the switch, the Claude app attached no field at all within 500 ms (`polls 0000000000`).
- 10:29:02: it attached 5 ms after the switch.
- Likely cause (guess): after the send, the Chromium web view had no active text input context until the focus moved inside the page again, for example by a click or when the reply finished. Diva cannot attach to a field the app does not offer. No fix.

# Spec proposals

## Profile option to re-activate the app after the switch
- Where: `spec/files/Diva - Spec.allium`, Profile and HotkeyPressedToStart.
- Proposal: add `reactivate_after_switch: Boolean` (default false). When true, after InputSourceSwitchedToDiva Diva activates itself and then the target app, before the field check.
- Reason: WoW attaches the input method only on activation. The spec has no such step yet. It stays in the code only if Bo's test shows no flicker.

## Marked text held steady
- Where: TextHeard (volatile).
- Proposal: state that `volatile` changes only when 3 decodes in a row agree, and that silence and noise are not decoded.
- Reason: otherwise TextHeard reads as "show every decode", which is what flickered.

# Questions

## Keep sentence ends at long pauses?
From: TextHeard / the recognizer. Cutting pauses longer than 0.77 s removes the capitals, but also some periods the model set because of a pause.
- [ ] A: Keep it (current): no wrong capitals, a few commas where a period was.
- [ ] B: Keep longer pauses (e.g. up to 1.5 s): more periods, but the capital after a pause may come back.

# Worth checking

- **Numbers chosen myself:**
  - VAD threshold 0.5;
  - 2 silence chunks kept after speech and 1 before;
  - context 3 s;
  - N=3 (from the caller).
  The 0.5 is Silero's usual value; FluidAudio's own default is 0.85. They were tuned on two recordings of one speaker in one room.
- **Latency:** a new word shows about 2 decodes later than before. Decodes now run once per 256 ms speech chunk, so that is about 0.5 s, plus up to 0.26 s until the VAD rates a chunk. The committed text is not delayed.
- **VAD load failure:** `Recognizer.load` now loads the VAD model too. If it cannot load, the model counts as failed and dictation is refused. That failure is loud rather than silent. The model is already in FluidAudio's cache on this Mac (the probe loaded it).
- **Settings window and the WoW option:** with Diva's settings window open, step 1 brings it to the front over WoW. Not handled.
- **Cutting pauses:** a soft word rated below 0.5 inside a long pause is lost. Not seen in the two recordings.
- `probe/vad/` (new) shows the VAD numbers per recording. `probe/windowed` now prints the seam capitals and the speech seconds and takes `--no-vad`. Both are listed in `probe/README.md`.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 11:11.
2. In TextEdit, press ⇧F12 and wait 3 s in silence. Expected: only "…".
3. Dictate German for a minute with a few long pauses (3 s or more), with some noise in between (typing, a cough). Expected:
   - first text after about 1.5 s of speech;
   - no capital after a pause in the middle of a sentence;
   - the marked text does not flicker on noise;
   - "…" each time everything is committed and you are silent.
4. Expected side effect: new words show about half a second later than before.
5. In WoW, once, press Telekin's ⇧F12 as usual. Watch whether the game flickers, and whether the chat gets the text.
6. Send the log lines from that press: `grep -A12 "⇧F12 in com.blizzard" ~/Library/Logs/Diva.log | tail -14`.
7. To turn the WoW option off: set `"reactivate_after_switch" : false` in `~/Library/Application Support/Diva/profiles.json`, then quit and start Diva.

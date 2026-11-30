# Diva

Dictation for the Mac with live text that keeps correcting itself while
you speak, and vocabulary per app (first use case: World of Warcraft,
through the Bo_Diva addon in
[wow-addons](https://github.com/stroborobo/wow-addons)). Telekin, the
author's controller app, sends the hotkey; the `Bo_Diva` add-on is the
World of Warcraft side that works with it.

## Requirements

- macOS 26 or later, and Xcode (the system's, for the Apple SDK; `swift`
  builds everything, there is no other toolchain).
- A signing identity for `make install` (default `Apple Development`): a
  stable signature keeps the microphone permission across rebuilds.
  `IDENTITY=-` signs ad hoc; it builds and runs, but macOS asks for the
  microphone and Accessibility again after every build.
- The interface is German only.
- The speech model (Parakeet TDT 0.6B v3, a few hundred MB) downloads on first
  use from the settings window; nothing is recognized before.

## asr-bench

Live side-by-side comparison of speech recognizers (ASR: automatic speech
recognition): one microphone, every engine's text versions logged.

```sh
swift build -c release --package-path asr-bench   # once; first model load takes ~14 min
asr-bench/.build/release/asr-bench                # live: space starts/stops a take, q quits
asr-bench/.build/release/asr-bench replay testdata/asr-bench/<run>/*.wav --fast --engines parakeet --words asr-bench/words-test.txt
python3 asr-bench/score.py asr-bench/refs.txt <all-engine log.jsonl> <log.jsonl>...
```

Engines: `parakeet`, `nemotron`, `whisper`, `apple`, `dictation`. Options:
`--lang en|de`, `--words FILE` (`term: alias, ...`), `--prompt TEXT`
(Whisper), `--boost N` (Nemotron), `--out DIR` (default
`testdata/asr-bench`, gitignored). The other engines' model licenses (their own, not
Diva's; Diva runs only Parakeet): Whisper large-v3-turbo, MIT (license tag of
[openai/whisper-large-v3-turbo](https://huggingface.co/openai/whisper-large-v3-turbo);
the Core ML conversion WhisperKit downloads was not checked separately); Nemotron 3.5 streaming (FluidInference's
Core ML port): the model card tags `openmdw-1.1` but its text names NVIDIA's
evaluation license, so treat it as non-commercial until that is settled;
`apple` and `dictation` are macOS's own engines, no download.

## probe/ime-spike

Experiment: an input method that replaces its marked text on its own
timer, the way live dictation would. `make -C probe/ime-spike install`, then add
"Diva Spike" under System Settings → Keyboard → Input Sources and press
`d` in a text field while it is active.

## Diva

Menu bar app with a thin input method inside; dictation with live text in
the focused field. Built from spec 0.3.1, source commit
`40aeee2311c075596f61cb9225f8bb82b4503bd5` (`spec/SOURCE.md`).

```sh
make test      # rules and profile file (swift test)
make install   # build, sign with "Apple Development", copy to /Applications, open
make uninstall # remove the app and the input method
make check     # fail when Sources/DivaCore imports anything but Foundation (it stays pure)
make clean     # remove every build product
make check-input-source  # headless: does System Settings' "add input source" sheet list Diva with a name (probe/nameless-row)
make check-recognition   # headless: German `say` speech through the windowing with the real model (model must be on disk)
make replay REC="<recording>.wav"  # replay a kept recording through the same windowing
```

Every dictation is kept as audio and text under
`~/Library/Application Support/Diva/Recordings/` and is never deleted
automatically (turn it off: `defaults write de.stroborobo.Diva keepRecordings -bool false`).

- `probe/`: experiments and checks; `probe/README.md` says what each showed.
- `spec/`: the spec snapshot this was built from; never edited here.
- `reports/`: one report per build run.

Layout: `Sources/DivaCore` (the spec's rules as one pure function, the
profile file, the wire format), `Sources/Diva` (menu bar app, recognizer,
settings), `Sources/DivaIME` (input method). Diva copies `DivaIME.app` to
`~/Library/Input Methods` at start when it is missing or older.

## Translation

Voice commands, said first in a dictation (checked only in the first text
shown; "Diva" is the wake word, "please" and punctuation don't matter):

- "Diva, translate to French" translates this dictation; "Diva, always
  translate to French" (also "keep translating…", "switch to French") turns
  French on for the app you are dictating into.
- "Diva, translation on" switches that app to keyword mode: a language name as
  the first word ("Spanish, …") translates that dictation. "Diva, translation
  off" ends any mode of the app.
- Modes live in memory (gone after a restart) and per app. A command tone
  (Tink) confirms a command; the warning tone says "Diva …" was no command: that dictation shows everything heard marked, commits nothing and drops it at stop.
  The placeholder reads "FR …" while translating, "TR …" in keyword mode.

The translation runs on the Mac with Apple's Translation framework; the
languages (French, and the language you speak) must be added in System
Settings → General → Language & Region → Translation Languages, else Diva
plays the warning tone and dictates untranslated.

## Tones

Start, end and an unexpected end each have their own soft tone, synthesized
in `Sources/DivaCore/Tones.swift` from the spec's table (no sound files);
the command and warning tones stay the system sounds Tink and Basso.

## Status

Spec 0.4.2 built; see the newest file in `reports/` for what was tried and
what is still to check by hand (World of Warcraft with Telekin).
`asr-bench` and `probe/ime-spike` are the experiments that led to it.

## Entscheidungen

- Text and commands between app and input method travel over two local
  message ports (`de.stroborobo.diva.app`, `de.stroborobo.diva.ime`), not
  over distributed notifications, which other processes can read.
- Profiles: `~/Library/Application Support/Diva/profiles.json`, strict:
  an unknown key is an error, the settings window shows it and nothing is
  written until the file is fixed. The earlier forms still read:
  `return_before_start`/`return_after_commit` (true is Return) and a
  Boolean `reactivate_after_switch`; the next save writes today's form.
- Translation: `TranslationSession(installedSource:target:)` (macOS 26, no
  view needed, `probe/translation`); the source language comes from
  `NLLanguageRecognizer`. One live translation runs at a time, the newest
  text waits (about 0.1-0.5 s each); `VoiceGate` holds every recognition back
  until the first one that can be checked (1.5 s of speech, and not a start
  that could still grow into a command); after a failed live translation the next
  recognition is shown untranslated.
- Hotkey: Carbon `RegisterEventHotKey` for ⇧F12 (no permission needed).
- The recognizer windows the audio itself (spec Technique; `probe/windowed`):
  segment ≥ 8 s confirms words ending 3 s before the end, cutting in a pause
  of ≥ 0.1 s when there is one (`DivaCore.Segmenter`).
- The "…" is a placeholder: when focus leaves before the first text, it is
  not committed into the field (the spec text would commit it).
- Keys typed while Diva dictates are swallowed by the input method.

## License

Diva is released under the ISC license ([LICENSE](LICENSE)).

Dependencies and the model, each under its own license:

| Component | License | Source |
| --- | --- | --- |
| FluidAudio (`Package.swift`; ASR runtime) | Apache License 2.0 | https://github.com/FluidInference/FluidAudio |
| WhisperKit (`asr-bench` only) | MIT | https://github.com/argmaxinc/WhisperKit |
| swift-argument-parser (pulled in by the packages above) | Apache License 2.0 | https://github.com/apple/swift-argument-parser |
| Parakeet TDT 0.6B v3 model (downloaded at runtime; NVIDIA's model, Core ML conversion by FluidInference) | CC BY 4.0 | https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3, https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml |

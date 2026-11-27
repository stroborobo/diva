# Diva

Dictation for the Mac with live text that keeps correcting itself while
you speak, and vocabulary per app (first use case: World of Warcraft,
through the Bo_Diva addon in
[wow-addons](https://github.com/stroborobo/wow-addons)).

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
`testdata/asr-bench`, gitignored). Build with the system toolchain, not
under `direnv exec`.

## ime-spike

Experiment: an input method that replaces its marked text on its own
timer, the way live dictation would. `make -C ime-spike install`, then add
"Diva Spike" under System Settings → Keyboard → Input Sources and press
`d` in a text field while it is active.

## Diva

Menu bar app with a thin input method inside; dictation with live text in
the focused field. Built from spec 0.1.0, source commit
`8e193b26bca696cec7b0ae1f1381ded96ad048e2` (`spec/SOURCE.md`).

```sh
make test      # rules and profile file (swift test)
make install   # build, sign with "Apple Development", copy to /Applications, open
make uninstall # remove the app and the input method
```

Layout: `Sources/DivaCore` (the spec's rules as one pure function, the
profile file, the wire format), `Sources/Diva` (menu bar app, recognizer,
settings), `Sources/DivaIME` (input method). Diva copies `DivaIME.app` to
`~/Library/Input Methods` at start when it is missing or older.

## Status

Spec 0.1.0 built; see the newest file in `reports/` for what was tried and
what is still to check by hand (World of Warcraft with Telekin).
`asr-bench` and `ime-spike` are the experiments that led to it.

## Entscheidungen

- Text and commands between app and input method travel over two local
  message ports (`de.stroborobo.diva.app`, `de.stroborobo.diva.ime`), not
  over distributed notifications, which other processes can read.
- Profiles: `~/Library/Application Support/Diva/profiles.json`, strict:
  an unknown key is an error, the settings window shows it and nothing is
  written until the file is fixed. The earlier forms still read:
  `return_before_start`/`return_after_commit` (true is Return) and a
  Boolean `reactivate_after_switch`; the next save writes today's form.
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

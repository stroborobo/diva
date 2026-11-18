# Diva

Dictation for the Mac with live text that keeps correcting itself while
you speak, and vocabulary per app (first use case: World of Warcraft,
through the Bo_Diva addon in `~/src/stroborobo/wow-addons`). Concept and
state live in the vault project note *Diva*.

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
`2a3f7a6899804a602f6317355427f0e5dea7a6d8` (`spec/SOURCE.md`).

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
  written until the file is fixed.
- Hotkey: Carbon `RegisterEventHotKey` for ⇧F12 (no permission needed).
- has_text_field is decided by switching to Diva's input source and waiting
  up to 300 ms for the input method to attach to a field; the source goes
  back when none does. This needs no Accessibility.
- Recognizer: FluidAudio's `SlidingWindowAsrManager` shows no text before
  its first window is full (7 to 13 s; `probe/sliding-window`), which breaks
  the yardstick (text after about 1 s). Diva windows itself on `AsrManager`:
  it decodes the audio since the last confirmed word again and again and
  confirms words that ended 3 s before the end once the segment is 8 s long
  (`DivaCore.Segmenter`; `probe/windowed`). A required spec update.
- Keys typed while Diva dictates are swallowed by the input method.

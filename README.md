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

## Status

Spec 0.1.0 handed over from the vault (`spec/`); the app is not built
yet. `asr-bench` and `ime-spike` are the experiments that led to it.

## Entscheidungen

Decisions on open points of the spec go here.

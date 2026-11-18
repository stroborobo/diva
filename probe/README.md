# probe

One line per probe: what it showed.

- `hotkey-synthetic/`: Carbon `RegisterEventHotKey` (⇧F12) registers fine without any permission (status 0). Synthetic `CGEvent` presses posted at the hid, session and annotated-session tap did not fire it, but the process was not Accessibility-trusted, so posting was probably dropped: inconclusive. Needs a re-run with the terminal granted Accessibility, and with real Telekin events.
- `tis-enable/`: `TISCreateInputSourceList` lists sources; the spike IME is not installed on this Mac, so enabling and selecting from code (spec: "Diva enables its own input source itself") was not tried. Open: whether `TISEnableInputSource` works for a registered IME without a visit to System Settings.
- FluidAudio 0.18.3 (read, not run): `SlidingWindowAsrManager` has `confirmedTranscript`/`volatileTranscript`, `transcriptionUpdates`, `finish() -> String` (maps to FinalRecognitionRequested), `minContextForConfirmation` default 10 s. Its `language` is a script-filter hint for the multilingual v3 model (`Language?` enum), not a ISO 639-1 string.

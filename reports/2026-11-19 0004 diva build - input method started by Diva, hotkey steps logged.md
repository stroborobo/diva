---
type: report
description: "Fix run: Diva starts its input method itself instead of relying on macOS (whose launch failed with -50), logs every hotkey step to ~/Library/Logs/Diva.log, and keeps the settings window in front while setup is incomplete."
created: 2026-11-19T00:04:19+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-opus-5-5
---

# Result

Diva now starts its input method itself and waits until it answers before switching to it. Every ⇧F12 press is logged step by step in `~/Library/Logs/Diva.log`. The settings window comes to the front from the menu and floats above other windows while setup is incomplete.

This is a follow-up of `reports/2026-11-18 2331 diva build - nameless row was the deleted spike in a stale settings cache.md`, after Bo's hand check.
- Commit `b34210d`.
- `swift test`: 43 pass.
- `make install` ran. The log after start shows the input method answering.
- Not tested: a real ⇧F12 press. It would switch input sources, which this run must not do, so the result is likely but not certain. Hand checks below.

## 1. Error tone on every ⇧F12

**Found (tested):**
- macOS never started DivaIME after Bo added Diva at 23:46. There are no DivaIME log entries after that.
- At 23:46:30 `imklaunchagent`, the macOS agent that starts input methods for apps, logged `LaunchInputMethod() Error, status=-50` and then "NO Endpoint". It never got as far as calling Launch Services.
- Bo's later presses produced no request to `imklaunchagent` at all. So the switch to Diva went nowhere: the HUD flashed, the source went back to "A", and with no field attached the field check failed and played the tone.
- For comparison, the spike at 20:04: "NO Endpoint", then a Launch Services launch, then the spike running 0.3 s later.

**Cause (inferred):**
- `imklaunchagent` takes the input method's executable path from the requesting app (`kInputMethodExecutablePathKey`). It rejects that request with -50, a parameter error, before trying to launch.
- The most likely reason is the requesting app's own, stale list of input sources, which doesn't know Diva. That is the same mechanism as the nameless row in the last run. 28 app caches in the user cache folder still don't list Diva.
- `TISRegisterInputSource` doesn't refresh them. Tested: I called it once for the installed bundle, and no app cache changed in the next 20 s.

**Also tested:**
- Started directly (Launch Services, in the background, no window), DivaIME runs.
- It registers its endpoint with `imklaunchagent` ("Received setIMKXPCEndpoint … from InputMethod").
- It answers `ping` and `hasField` on its port.
- So the handshake works once DivaIME runs; only macOS's launch fails.

**Fix (`Sources/Diva/Controller.swift`, `Sources/Diva/System.swift`):**
- Diva starts DivaIME at start (`ensureIME`).
- Before every switch, Diva checks again with `ping` and starts DivaIME if it doesn't answer, waiting up to 3 s. The client app then finds an input method that is already running, and `imklaunchagent` has nothing to launch.
- Measured after `make install`: DivaIME answered 982 ms after Diva started it (cold start).
- The field check now starts after the switch, not at the hotkey. Otherwise a start of up to 3 s would eat the 150 + 300 ms wait.
- In `Sources/DivaIME/main.swift`, the IMK server and the message port are kept alive explicitly (`withExtendedLifetime`). Before, `_ = server` and a local `port` relied on the optimizer not releasing them. They did answer in the test, but a released port stops answering silently.

**Log (`Sources/DivaCore/Log.swift`):**
- Both processes append lines to `~/Library/Logs/Diva.log`. It never contains dictated text.
- At more than 1 MB, the log moves to `Diva.log.old` when Diva starts.
- App lines:
  - start and version
  - install result and whether the source is ready
  - input method start and the time until it answers
  - each ⇧F12: frontmost app and pid, current source, dictation state
  - every refusal with its reason
  - the switch: `begin` answered, `TISSelectInputSource` status, current source afterwards
  - the field check: first and last poll with the source at that moment, or the poll and milliseconds when the field attached
  - source restore and recognizer start failures
- Input method lines: start with pid and version; port and IMK server up; attached to and detached from a field, with the client's bundle id; field lost during dictation; `begin`/`end`.

## 2. Settings window disappearing

- Before: the window came up with cooperative `NSApp.activate()` plus `makeKeyAndOrderFront`. For a menu bar app that isn't active, macOS may keep the window behind the frontmost app.
- Chosen, the simplest that holds:
  - "Einstellungen …" activates Diva with `activate(ignoringOtherApps:)` and calls `orderFrontRegardless`.
  - While any setup line is open (model, microphone, Accessibility, input source; the same lines the menu shows), the window floats above other apps' windows. It goes back to a normal level as soon as everything is ready.
- Not done: bringing the window back on reactivation. A menu bar app is only reactivated through its menu, and "Einstellungen …" now covers that.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build.
2. Click into a text field in TextEdit and press ⇧F12. Expected: "…" appears, then text as you speak; press ⇧F12 again to finish.
3. Do the same in WoW with the chat open.
4. If either one still plays the error tone, send `~/Library/Logs/Diva.log` (or its last 40 lines).
   - The `app:` lines say which step failed: no answer from the input method, a select status other than 0, the source falling back right after the switch, or a field that never attached.
   - An `ime: attached to a field in …` line, or its absence, says whether macOS connected the field.
5. Open "Einstellungen …" from the menu bar while another app is in front. Expected: the window is in front. While a setup line is open, it stays above System Settings.

# Spec proposals

None.

# Questions

## Clear other apps' stale input source caches too?
From: `spec/files/Diva - Spec.allium`, input source setup. This repeats the question from the previous report, now with evidence that stale app lists may block the input method's launch. If a press in an app still fails with Diva's input method running, the log will show the source falling back right after the switch. Then the app's own list doesn't know Diva, and only clearing its cache and restarting that app would help.
- [ ] A: Wait for the log from hand checks 2–3 (current).
- [ ] B: Diva clears every per-app input source cache in the user cache folder that lacks Diva, at start; the affected apps need a restart once.

# Worth checking

- Diva keeps DivaIME running from its start, as the spike did. It costs one idle background process. Its start no longer depends on macOS's launch path.
- The 3 s wait for the input method happens on the first press only if DivaIME died. The log says so when it happens.
- The settings window floats while any menu line is open, including "Bedienungshilfen nicht freigegeben". Accessibility is only needed for profiles that press Return, so without that permission the window floats whenever it is open; closing it works as before.
- `activate(ignoringOtherApps:)` is deprecated since macOS 14 but still works; it is used only for the explicit "Einstellungen …" click.
- The cause of the -50 is inferred from `imklaunchagent`'s strings and logs, not proven. The fix avoids that launch path whatever the cause.

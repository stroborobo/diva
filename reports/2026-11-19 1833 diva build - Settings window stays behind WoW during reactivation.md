---
type: report
description: "Fix run: with Diva's Settings window open in the background, the reactivation step no longer brings it to the front over WoW, and its field never counts as the dictation's field."
created: 2026-11-19T18:33:32+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 4cdd86b
agent: claude/claude-opus-5-5
---

# Result

The reactivation step now works with Diva's Settings window open. The window stays behind WoW, and its field never counts.

This is a follow-up of `reports/2026-11-19 1830 diva build - WoW dictation no longer ends at once.md`, after the caller's note that the Settings window is open in the background most of the time.
- Commit `9f0e569`.
- `swift test`: 83 XCTest tests and 1 Swift Testing test pass.
- `make install` ran at 18:33, with no dictation running. The log shows the input method answering after 335 ms.
- The restart closed the Settings window. Bo has to open it again from the menu.
- Not tested: the window behaviour. It needs a real activation, which this run must not trigger.

## Settings window in front (fix, untested)
- **Before:** `NSApp.activate()` brings an app's visible windows to the front. So the open Settings window showed over WoW for about 50 ms, and its field attached to the input method. That attach made the dictation end, which was fixed in `46c9451`.
- **Now** (`Controller.reactivate`):
  1. Right before Diva activates itself, every visible titled window of Diva is taken off screen (`orderOut`). The menu bar item is not titled and stays.
  2. Diva activates itself and hands the front back to the app, as before.
  3. Then the windows are put back at the back of the window order (`orderBack`), behind WoW. They are not activated.
- The log line says how many windows were taken off screen: `reactivate: activating Diva +N ms, 1 of its windows taken off screen meanwhile`.

## Diva's own field (fixed and tested in the run before)
- `FieldTracker` ignores every client of Diva's own app (`46c9451`). It is never the field, never a takeover and never a focus loss. The replay test `testDivasOwnFieldDuringTheReactivationIsNeitherTheFieldNorAFocusLoss` is built from the 18:27:00 lines.
- With the window off screen, its field should no longer attach at all. If it does, it is ignored.

## WoW crash
- The crash time is unknown, and Diva's log has nothing beyond the 18:27:18 detach.

# Spec proposals

None.

# Questions

None.

# Worth checking

- **Window level while setup is incomplete:** while something is missing (model, microphone, input source, Accessibility), the Settings window floats above other apps. `orderBack` then puts it back at the floating level, above WoW. In that state a dictation is refused anyway.
- **Only titled windows are handled:** a Diva window without a title bar (none exists today) would still come to the front.
- **Ordering back an inactive app's window (inferred from AppKit docs):** `orderBack` places it behind all windows of its level, also other apps' windows. Not seen on screen.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 18:33.
2. Open Diva's Settings window from the menu bar, then switch to WoW. The window stays open behind WoW.
3. Visit the Claude app and come back, so WoW's field is not attached and the reactivation runs.
4. Press Telekin's ⇧F12 and dictate a line. Expected:
   - the Settings window does not flash over WoW;
   - the dictation runs;
   - the text reaches the chat.
5. After the dictation, switch away from WoW. Expected: the Settings window is still open.
6. Send the lines: `grep -E "⇧F12|reactivate:|field check|field lost|dictation (done|ended)" ~/Library/Logs/Diva.log | tail -12`.

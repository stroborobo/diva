---
type: report
description: "Fix run: Diva's Return no longer carries a still-held ⇧ from Telekin's ⇧F12, and one hotkey press now logs the matched profile, held keys, step timing and every field poll in ~/Library/Logs/Diva.log."
created: 2026-11-19T00:15:21+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-opus-5-5
---

# Result

Diva's "Return before" is now a plain Return even while Telekin still holds ⇧. One press of ⇧F12 writes a complete trace to `~/Library/Logs/Diva.log`, so one press in WoW and one in TextEdit show where it stops.

This is a follow-up of `reports/2026-11-19 0004 diva build - input method started by Diva, hotkey steps logged.md`, after Bo reported that Telekin in WoW ends in the error tone after the input source HUD flashes.
- Commit `1838462`.
- `swift test`: 43 XCTest tests and 1 new Swift Testing test pass.
- `make install` ran at 00:15. The log shows version 261119.0009 starting, and the input method answering after 1007 ms.
- Not tested: a real press. It would switch input sources, which this run must not do.

## What the log says so far (read)
- `Diva.log` has no ⇧F12 line between the 00:04 build and this install at 00:15. So Bo's WoW press did not reach the 00:04 build, which was the first to start the input method itself. That press most likely hit the build before it, where macOS failed to start the input method (status -50, see the earlier report). That alone explains the HUD flash plus the error tone.
- So the 00:04 fix is still untried in WoW. The hand checks below try it, with the new logging.

## Does WoW take a third-party input method? (read, partly inferred)
- **Yes, it can (read):** WoW's binary (`/Applications/World of Warcraft/_forever_/World of Warcraft.app`) contains the macOS text input client methods: `setMarkedText:selectedRange:replacementRange:`, `insertText:replacementRange:`, `firstRectForCharacterRange:actualRange:`, `hasMarkedText`, `unmarkText`, `validAttributesForMarkedText`, and `interpretKeyEvents:`. An input method writes through exactly these. `firstRectForCharacterRange` is also how macOS learns where the chat field is, which matches Bo's "finds the chat field's position".
- **Not sandboxed (read):** WoW keeps no private input source cache (`$DARWIN_USER_CACHE_DIR/com.blizzard.worldofwarcraft` holds only Metal and GPU caches). The stale list that blocked the launch elsewhere does not apply to WoW.
- **The spike in WoW is not proven (read):** `DivaSpike.log` records no client app. Its one long dictation mentions WoW in its text, but it addresses the reader of the field, which fits the Claude window better than WoW chat. The unified log no longer has entries from that time. Whether WoW ever activated a third-party input method on this Mac stays open. The `ime: attached to a field in com.blizzard.worldofwarcraft` line answers it on the first press.
- **Open (inferred):** WoW may enable its text input context only while the chat edit box has the focus. Then the input method can attach only after the Return has opened the chat. The log now shows both times.

## Fix: Return without held modifiers (inferred cause, tested build)
- `Keys.pressReturn` (`Sources/Diva/System.swift`) creates the key events from the HID system state. Such an event copies the modifiers held at that moment. The Carbon hotkey fires on the key-down of F12, while Telekin's ⇧ is still down. So "Return before" reached WoW as ⇧Return, which may not open the chat.
- The events' flags are now cleared, so it is a plain Return either way.
- Whether ⇧ was really held shows in the log (`keys held ⇧`).

## Logging added
- At ⇧F12:
  - frontmost app and pid, current source, dictation state, keys held;
  - the matched profile (name, Return before/after, language) or `none`;
  - model, microphone, input source and Accessibility state as the rules see them.
- `pressing Return in <app> +N ms, keys held …`.
- `switched to Diva +N ms`: `begin` answered, select status, source afterwards, frontmost app.
- Every poll in one line, as one character each (`1` field, `0` none, `-` input method unanswered), with its window in ms after ⇧F12. Example: `polls from 160 ms to 470 ms after ⇧F12: 0000000000`. `DivaLog.polls` is tested.
- `field check +N ms`: result, source, frontmost app.
- `restoring source … +N ms`.
- Input method: `begin; field already attached: true/false`, next to the existing `attached to a field in <bundle id>` and `detached from …` lines.

## How the log settles it
| Log after one Telekin press in WoW | Means |
|---|---|
| no `⇧F12` line | the synthetic press did not reach Diva's hotkey |
| `profile: none` | WoW's bundle id does not match the profile; no Return is pressed |
| `hotkey refused: …` | a setup check failed, with its reason |
| `keys held ⇧` at Return | ⇧ was held; now cleared, so the chat should open |
| no `ime: attached … worldofwarcraft`, polls all `0` | WoW never attached Diva's input method within the window |
| `attached … worldofwarcraft` after `field check` | WoW attaches, but later than 470 ms; the wait is too short for WoW |
| polls with `-` | the input method stopped answering |

The TextEdit press is the control: there, `attached to a field in com.apple.TextEdit` should come before the first poll.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 00:15.
2. In WoW, with the chat closed, press Telekin's ⇧F12 once. Wait for the tone or the text, then press it again if dictation started.
3. Click into a TextEdit document and press ⇧F12 once, then again.
4. Send the lines of `~/Library/Logs/Diva.log` from 00:15 on (or the last 60 lines).

# Spec proposals

None.

# Questions

## Wait longer for the field in apps with "Return before"?
From: `spec/files/Diva - Spec.allium`, HotkeyStartsDictation and FieldFound (field check 150 ms + 300 ms). If the log shows WoW attaching the input method after the field check, the window is too short for a game that opens its chat a frame or more after the Return.
- [ ] A: Wait for the log first (current).
- [ ] B: For profiles with "Return before", start the field check only after the input method attaches or after 1 s, whichever comes first.

# Worth checking

- Clearing the Return's flags changes behaviour only when a modifier is held at that moment. A user who holds ⇧ on purpose cannot send ⇧Return through Diva; the spec only asks for Return.
- The log now reads the held modifiers from the combined session state. That is a read, needs no permission, and logs no key other than ⌃⌥⇧⌘.
- The cause is inferred: no WoW press has reached a build that starts the input method itself, so the -50 failure may have been the only cause. The log tells both apart.
- The input method's `hasField` stays true after a field detaches until `end`. This is unchanged. The new `field already attached` line shows whether that ever matters.

---
type: report
description: "Each profile now has a \"Fensterwechsel\" menu (nie / wenn kein Feld / immer). With \"wenn kein Feld\", Diva leaves the app in front when its field is already attached after the switch. Bo's Wow profile is set to it."
created: 2026-11-19T18:03:20+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 4cdd86b
agent: claude/claude-opus-5-5
---

# Result

The window switch is now a per-profile choice: "nie", "wenn kein Feld" or "immer". You pick it in the profile row's "Fensterwechsel" menu in Settings. Bo's Wow profile uses "wenn kein Feld". So a press while WoW's chat field is still attached no longer takes the front away from the game.

This is a follow-up of `reports/2026-11-19 1747 diva build - dictation ends when another app's field takes the focus.md`, built on spec snapshot 4cdd86b.
- Commit `bb6e6ac`.
- `swift test`: 81 XCTest tests and 1 Swift Testing test pass. 2 of them are new; 2 were extended.
- `make install` ran at 18:03, after the last dictation had ended (17:56:19). The log shows version 261119.1803 and the input method answering after 406 ms.
- Not tested: a press in WoW, and the Settings window (not opened, as asked).

## What changed
- **`Reactivation { never | when_no_field | always }`** (`Sources/DivaCore/Rules.swift`) replaces the Boolean in `Profile.reactivateAfterSwitch`. New profiles get `never`.
- **HotkeyStartsDictation:** emits `appReactivationRequested(bundleID, mode)` after `inputSourceSwitchedToDiva` when the profile's value is not `never`.
  - The field check (`fieldCheckRequested`) now comes last among the effects.
  - The app runs the effects in order, so the 150 ms wait still starts after the switch and the reactivation, as before.
- **when_no_field** (`Controller.reactivate`): right after `TISSelectInputSource`, Diva asks the input method for the attached field.
  - If it is the target app's field, nothing happens. The log says `reactivate: when_no_field, field of com.blizzard.worldofwarcraft attached +N ms: not reactivating`.
  - Otherwise it reactivates, and the log says `reactivate: when_no_field, no field of … attached (input method: none) +N ms: reactivating`, followed by the timed steps as before.
- The `profile:` line at ⇧F12 now also shows `reactivate never|when_no_field|always`.
- **Settings:** each profile row has a menu "Fensterwechsel" with "nie", "wenn kein Feld", "immer". There is no other UI change.

## profiles.json
- **Migration on read:**
  - `true` becomes `always`;
  - `false` or a missing key becomes `never`;
  - the strings `never`, `when_no_field` and `always` are read as they are;
  - anything else is an error that names the allowed values.
- The next save writes the string form.
- Bo's "Wow" profile is set to `"when_no_field"` (it was `true`). The file is valid JSON. The 18:03 restart loaded it; the log does not record this.
- **Unknown fields:** the file has none. Reading stays strict as before: an unknown key is an error that names it, so nothing is dropped silently. See *Worth checking*.

## From today's log (read)
- The presses where Bo stayed in WoW (17:46:51, 17:47:24, 17:48:13) logged `begin; field already attached: com.blizzard.worldofwarcraft`. With `when_no_field` they now skip the reactivation.
- The presses after a visit to the Claude app (17:48:52, 17:49:55, 17:53:45) logged `none`. They still reactivate.
- The check runs after `TISSelectInputSource`, not at `begin`. If WoW toggled its field in those few ms, the result could differ from the `begin` line. Both lines are logged.

# Spec proposals

None.

# Questions

None.

# Worth checking

- **"Keep unknown fields" vs. strict reading (decided myself):** the caller asked to keep unknown fields. `profiles.json` has been read strictly since the first build: an unknown key stops reading and names the key, and Diva saves nothing while the file is unreadable. So no field can be lost. I kept strict reading, because the spec defaults ask for strict input. Bo's file has no unknown field.
- **Untested by the cause:** whether WoW takes the text without reactivation when its field was already attached. That is Bo's hand test below.
- **Order of effects:** `fieldCheckRequested` moved from before the switch to after it in the effect list. In the app nothing changes: the timer used to start after the switch too. The tests now expect the new order.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 18:03.
2. In WoW, without visiting another app first, press Telekin's ⇧F12 and dictate a short line.
3. Expected: no cursor flash, and held movement keeps going. Check whether the text reaches the chat.
4. Then switch to the Claude app and back, and press ⇧F12 again in WoW. Expected: the reactivation runs as before (cursor shows), and the text arrives.
5. Send the `reactivate:` lines from both presses: `grep "reactivate:\|field check" ~/Library/Logs/Diva.log | tail -8`.
6. If WoW ignores the text in step 2, set "Fensterwechsel" to "immer" in Settings.

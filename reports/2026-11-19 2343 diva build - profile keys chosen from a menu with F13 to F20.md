---
type: report
description: "Each profile now picks a key before start and a key after commit from a menu (keine, Return, Esc, F13–F20) instead of the two Return checkboxes. Existing profiles keep their Return keys."
created: 2026-11-19T23:43:39+01:00
via: autoforge
project: diva
operation: implement
spec-commit: c61e740
agent: claude/claude-opus-5-5
---

# Result

Each profile now picks its keys from two menus, "Taste vorher" and "Taste nachher": keine, Return, Esc, F13 to F20. They replace the checkboxes "Return vorher" and "Return nachher". Bo's Wow profile keeps Return before and after.

This is a follow-up of `reports/2026-11-19 1833 diva build - Settings window stays behind WoW during reactivation.md`, built on spec snapshot c61e740 (source commit `8e193b2`).
- Commit `2e2ce24`.
- `swift test`: 86 XCTest tests and 1 Swift Testing test pass. 3 are new; 5 were changed.
- `make install` ran at 23:42. Its last step failed (see *Install*), and Diva was started again by hand at 23:42:44. The log shows version 261119.2340 and the input method answering after 320 ms.
- Not tested: a real key press. Posting one would reach the app in front on Bo's screen.

## What changed
- **`ProfileKey { none | return | escape | f13 … f20 }`** (`Sources/DivaCore/Rules.swift`).
  - `Profile.keyBeforeStart` and `keyAfterCommit` replace the two Booleans. New profiles get `none`.
- **Effect `keyPressed(key)`** replaces `returnPressed`, at the same places: before the switch at start, and after the input source is restored at commit.
  - Accessibility is needed only when one of the two keys is not `none`.
- **Settings:** two menus per profile row, "Taste vorher" and "Taste nachher". The Accessibility row now says "(nur für Tasten vorher und nachher nötig)".
- **Log:** the `profile:` line shows `key before …, key after …`. The press logs `pressing F13 in <app> +N ms, keys held …` (or `Return`, `Esc`).

## The key press (read, probe)
- The press takes the same path as Return did (`Keys.press`, `Sources/Diva/System.swift`):
  - a key down and a key up from a HID-state source;
  - posted at the HID event tap;
  - with the flags set to what the key carries by itself, so a ⇧ still held from Telekin's ⇧F12 is not sent along (the fix from run 0015).
- **Key codes** (HIToolbox `Events.h`): F13 0x69, F14 0x6B, F15 0x71, F16 0x6A, F17 0x40, F18 0x4F, F19 0x50, F20 0x5A, Esc 0x35.
- **Flags:** F13–F20 are sent with the function flag, as a real keyboard sends F-keys. Return and Esc are sent with no flags, as before.
- **Probe `probe/keys/`:** it builds each event and reads it back as `NSEvent`, without posting anything.
  - F13–F19 read back as the function keys U+F710–U+F716 with the function flag. macOS adds that flag for them even when the flags are cleared.
  - F20 reads back as U+0010 and gets no flag on its own. This Mac's keyboard layout maps no function-key character to it. Its key code is still 90.
  - So an app that binds by key code (likely for games, inferred) sees F20 like the others. An app that binds by character may not see it as F20.
- Whether WoW takes F13–F20 as bindings was not checked, as asked.

## profiles.json migration
- **Read:**
  - `key_before_start` and `key_after_commit` take a key name: `"none"`, `"return"`, `"escape"`, `"f13"` … `"f20"`.
  - The earlier `return_before_start` and `return_after_commit` still read: true becomes `"return"`, false becomes `"none"`.
  - A missing key reads as `"none"`.
  - Errors, each naming the profile and the field:
    - an unknown key name;
    - a Boolean in the new field, or text in the old one;
    - both forms in one profile.
- **Write:** only the new form. The next save rewrites the file that way; until then, Bo's file stays as it is.
- Bo's file was not edited. Its Wow profile has `return_before_start: true` and `return_after_commit: true`. That shape is a test case (`testTheEarlierReturnBooleansAreMigrated`) and reads as Return before and after.

## Install
- Bo was dictating in WoW during this run: dictations ended at 23:39:43 and 23:41:56. The install ran after the last one had ended. No dictation was cut off.
- `make install` stopped Diva, copied the build, then `open` failed: `_LSOpenURLsWithCompletionHandler() failed with error -600`. So Diva was not running from 23:42 until I started it again with `open /Applications/Diva.app` at 23:42:44.
- At 23:42:46 and 23:42:48, two ⇧F12 presses were refused with `noTextField`. The log names `com.apple.loginwindow` as the app in front, not WoW. `lsappinfo front` showed WoW in front 20 s later. Cause unknown; see *Worth checking*.

# Spec proposals

None.

# Questions

None.

# Worth checking

- **Old field names still read (decided myself):** the spec defaults ask for strict input, and Bo's file must keep working. So the old names are allowed only in their old Boolean form, and never together with the new name. Nothing is guessed and nothing is lost.
- **New key fields are optional (decided myself):** a missing field reads as `none`, like `reactivate_after_switch` in run #8. The old Return fields were required before.
- **Function flag on F13–F20 (decided myself):** it mirrors a real keyboard, and macOS adds it for F13–F19 anyway. Not seen in an app.
- **`make install` and error -600:** `open` failed right after `pkill -x Diva`. That is likely because the old process was still exiting (guess). If it happens again, the Makefile could wait until Diva has exited before `open`. I did not change it.
- **`com.apple.loginwindow` in front at the first two presses after the restart:** possibly the freshly started app did not yet know which app was in front (guess). Those two presses did nothing besides the warning tone. If later presses in WoW name loginwindow too, that is a bug.
- **The first press after a restart may be refused** while WoW has not attached the new input method yet (seen after earlier installs).

## Hand checks for Bo
1. Nothing to install; Diva runs this build since 23:42:44. If the first press in WoW gives the warning tone, press again.
2. Press ⇧F12 in WoW and dictate a line. Expected: as before, Return before and after.
3. Open Settings from Diva's menu. Expected: the Wow row shows "Taste vorher: Return" and "Taste nachher: Return".
4. To try an F-key: bind it in WoW to open the chat, then set "Taste vorher" to that key. Dictate a line. Expected: the chat opens without Return. Whether WoW accepts F13–F20 is Bo's test.
5. If you pick F20 and WoW does not react, try F13–F19 (see *The key press*).
6. Send the lines: `grep -E "⇧F12|profile:|pressing|field check|dictation (done|ended)|refused" ~/Library/Logs/Diva.log | tail -12`.

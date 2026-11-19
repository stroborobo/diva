---
type: report
description: "Fix run: a dictation now ends when another app's field takes the focus, even when the dictation's app (WoW) never lets go of its field, and the input method refuses to write into any client that is not the dictation's field."
created: 2026-11-19T17:47:12+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 14d873e
agent: claude/claude-opus-5-5
---

# Result

A dictation started in WoW now ends as soon as another app's field gets the focus. The input method no longer writes into a client that reports another app.

This is a follow-up of `reports/2026-11-19 1112 diva build - speech-only decoding ends flicker and seam capitals.md`, after Bo's dictation started in WoW ended up in the Claude app (Diva.log, 17:40:35–17:41:52).
- Commit `e0bdea0`.
- `swift test`: 79 XCTest tests and 1 Swift Testing test pass. 2 of them are new: a replay of the IME events from the log.
- The replay test fails without the fix (tested: 1 of 2 fails with the new check turned off).
- `make install` ran at 17:46:30. The log shows version 261119.1744 and the input method answering after 328 ms.
- Bo's WoW presses right after the install (17:46:36 and 17:46:51) dictated and committed into WoW. The new write check refused nothing there, so WoW's client reports WoW's bundle id.
- Not tested: switching apps during a dictation. It would need a real app switch.

## 1. Why the Claude app's field did not end the dictation (read, reproduced in a test)
- **Cause:** the focus-loss rule (`FieldTracker.isFocusLoss`) only ran on a deactivate or commit request of the dictation's own client.
  - WoW never deactivates its client when it goes to the background. It only sends attach/detach pairs when it becomes active again.
  - So at 17:40:37.787, the Claude app's client attached while WoW's client stayed attached as far as Diva could tell. Nothing asked whether the focus had moved.
  - The WoW pairs at 17:40:38.736 were rightly read as toggles.
  - The toggle window did not swallow anything, and the reactivate step did not change the dictation's field. In the log, the field stayed WoW's client throughout.
- **Why the earlier test passed:** "another field in the same app" always had a deactivate of the first field before it. TextEdit sends one; WoW doesn't.
- **Fix:** another client attaching during a dictation is now checked like a deactivate.
  - `toggleWindow` + 10 ms later (`FieldTracker.isTakenOver`): if the dictation's client did not attach within 0.15 s of that moment, the focus moved.
  - Diva then ends the dictation as FocusLeavesField. The log says `another field took the focus from <app> during dictation`.
- **Test:** `FieldTrackerReplayTests` (`Tests/DivaCoreTests/FieldTrackerTests.swift`) replays the log's events with the input method's timing:
  - the WoW attach before ⇧F12;
  - the reactivate pairs;
  - the Claude app attaching at 37.787;
  - WoW's later pairs;
  - the Claude app's own pair at 47.244.
  - Expected and seen: the dictation ends at 37.787. A second test shows that WoW's own pairs and the reactivate step end nothing.

## 2. Why the text went into the Claude app (cause not settled)
- The input method writes only through the controller of the dictation's field (`Session.target`, WoW's controller here). It called `client()?.insertText` on WoW's controller.
- So IMK delivered text sent to WoW's controller's client into the Claude app. The likely reason is that the client proxy follows the input session that is active now (inferred; IMK's behaviour is not documented).
- The first commit (36 characters, 17:40:58) matches the start of the recording's text, which Bo's Claude message lacks. So the first commit probably still reached WoW, and the later ones the Claude app (inferred from lengths only).
- **Fixes:**
  - With part 1 fixed, the dictation ends at the switch, before any later text exists.
  - As a second layer, every marked-text update and every commit first asks the controller's client for its bundle id. If that is not the dictation's field's app, nothing is written. The log says `refused to write: the client reports X, the dictation's field is in Y` (once per dictation), and the dictation ends as a focus loss.
- **Limit:** if a proxy ever delivers to another app while still reporting the old bundle id, the second layer cannot see it. Part 1 still ends the dictation at the switch.

## From the caller's notes (no action)
- WoW option C: all 5 presses at 17:40:02–17:40:35 passed the field check. Bo's presses at 17:46:36 and 17:46:51 did too. Flicker is still to be reported by Bo.
- The 3 near-silent WoW dictations: nothing in the log speaks against Bo not having spoken. With nothing marked, WoW shows the "…" only if its chat draws marked text, which is unknown.
- Bo decided A for the sentence ends at long pauses: the 0.77 s cut stays.
- New observation: the first press after the install (17:46:34) was refused with `no field`. WoW attached nothing to the freshly started input method until the next press. Restarting the input method while WoW runs costs one press (inferred from one case).

# Spec proposals

None. FocusLeavesField already says another field ends the dictation; this run makes the code follow it for an app that never releases its field.

# Questions

None.

# Worth checking

- **Marked text at a takeover (decided myself):** FocusLeavesField commits the marked text into the dictation's field. If the client then reports another app, the second layer refuses this, so that marked text is not written anywhere. It stays in the recording. I put "never into the wrong field" above "commit the rest".
- **Apps that swap clients inside one field:** an app that attaches a new client for the same field during a dictation, without re-attaching the old one within 0.15 s, now ends the dictation. That is loud, not silent. Not seen in the logs (TextEdit, Claude app, WoW).
- **The check costs one IMK call** (`bundleIdentifier()`) per marked-text update and commit.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 17:46.
2. Start a dictation in WoW and say a few words.
3. Switch to the Claude app (⌘Tab or a click) while still dictating. Expected: the dictation ends at once, and no text appears in the Claude app.
4. Send the log lines around the switch, including `another field took the focus` or `refused to write`: `grep -A30 "⇧F12 in com.blizzard" ~/Library/Logs/Diva.log | tail -40`.
5. Control: a dictation in TextEdit, then click into another TextEdit window. Expected: it ends as before.

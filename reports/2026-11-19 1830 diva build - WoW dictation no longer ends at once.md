---
type: report
description: "Fix run: a WoW dictation no longer ends at once with \"field lost\": WoW's commit request when its chat opens and Diva's own settings field during the reactivation no longer count as a focus change."
created: 2026-11-19T18:30:56+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 4cdd86b
agent: claude/claude-opus-5-5
---

# Result

WoW dictations no longer end right after they start. Since the 18:03 build, every press had stopped at once with `ime: field lost during dictation` and 0.0 s audio.

This is a follow-up of `reports/2026-11-19 1803 diva build - reactivation per profile never, when no field or always.md`.
- Commit `46c9451`.
- `swift test`: 83 XCTest tests and 1 Swift Testing test pass. 2 of them are new replay tests from the 18:27 log lines.
- `make install` ran at 18:30. The log shows version 261119.1829 and the input method answering after 332 ms.
- WoW was running at the install (pid 44314, started after the 18:27 exit). No dictation was running.
- Not tested: a press in WoW.

## 1. Without reactivation: WoW's commit request (read, test)
- **Cause:**
  - 18:27:11 and 18:27:15: WoW's field was attached at `begin`, so `when_no_field` skipped the reactivation.
  - WoW then asked to commit 12 ms later, when its chat opened. The input method treated a commit request like a detach: it ended the dictation unless the same client attached within 0.15 s. Without the reactivation's attach pairs, nothing attached near it, so the dictation ended 162 ms later.
  - Before 18:03 the reactivation always ran, and its pairs hid this. The caller's guess was right.
- **Fix:** a commit request alone is no longer a focus signal. It is only logged.
  - A field counts as lost only when its client detaches with no attach of it close by, or when another app's client takes over (run #7).
  - WoW's field stayed attached in both cases; it never detached.
- **Test:** `testWoWsCommitRequestWhenItsChatOpensEndsNothing` (`Tests/DivaCoreTests/FieldTrackerTests.swift`): attached before begin, commit request 12 ms after begin, another one later; the dictation ends nowhere.
- **Limit of this test:** which events trigger a check is decided in the input method (`Sources/DivaIME/main.swift`). The test's replay helper mirrors that by hand. So the test states the rule; it does not run the input method's code.

## 2. With reactivation: Diva's own field (read, test)
- **Cause:**
  - 18:27:00: no field was attached at `begin`, so Diva reactivated.
  - While Diva was in front, its own settings window's field attached (`attached to a field in de.stroborobo.Diva`) 3 ms before WoW's.
  - The rule "the first client attached after begin is the field" made Diva's settings field the dictation's field. The polls show `x` (another app's field) for that reason.
  - Diva's window detached 278 ms later, and the dictation ended as a focus loss.
  - The same happened at 17:46:21.
- **Fix:** `FieldTracker` ignores every client of Diva's own app (`Wire.appBundleID`). It is never the field, never a takeover and never a focus loss.
- **Test:** `testDivasOwnFieldDuringTheReactivationIsNeitherTheFieldNorAFocusLoss`, from the 18:27:00 lines. The field becomes WoW's, and nothing ends the dictation.
  - Without the fix, it fails (tested: 3 failures in the replay suite with the check removed).

## WoW exit at 18:27:18 (read)
- The log has only `detached from com.blizzard.worldofwarcraft` at 18:27:18.449, 2.6 s after the last dictation ended. Diva wrote nothing to WoW then.
- Nothing in Diva's log points to a cause.

# Spec proposals

None. FocusLeavesField speaks of the field losing the focus; a commit request was only the code's sign for it.

# Questions

None.

# Worth checking

- **Behaviour change in the Claude app (decided myself):** at 10:28:24 a dictation in the Claude app ended through its commit request followed by a detach and re-attach within 2 ms. That pair is a toggle, so the same sequence now does not end the dictation. If Bo relied on sending a message ending it, ⇧F12 now has to do that. A real focus change (another field or app) still ends it.
- **First press after the restart:** at 17:46:34, after the previous install, WoW's first press was refused with `no field`, because WoW attached nothing to the freshly started input method. The same may happen once now.
- **Diva's settings window open during a WoW press:** it comes to the front for about 50 ms during the reactivation (noted in run #6). It no longer ends the dictation.

## Hand checks for Bo
1. Nothing to install; Diva was restarted with this build at 18:30. If the first press in WoW gives the warning tone, press again.
2. In WoW, without visiting another app, press Telekin's ⇧F12 and dictate a line. Expected: the dictation runs, and `reactivate: when_no_field, field … attached: not reactivating` appears in the log. Check whether the text reaches the chat.
3. Switch to the Claude app and back, then press again in WoW. Expected: the reactivation runs, and the dictation keeps running.
4. Optional: the same with Diva's settings window open.
5. Send the lines: `grep -E "⇧F12|reactivate:|field check|field lost|took the focus|dictation (done|ended)" ~/Library/Logs/Diva.log | tail -20`.

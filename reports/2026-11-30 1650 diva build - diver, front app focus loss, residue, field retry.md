---
type: report
description: "\"Diver\" is a wake word; a command is stripped as finally heard (no \"s.\" left over); the front app decides a lost focus, so switching to Safari ends the dictation; a press soon after an end retries the field check once."
created: 2026-11-30T16:50:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: b1ae0ed47088b1b637d74c9aa90319486bdbbd9f
agent: claude/claude-sonnet-5-5
---

# Result

Spec 0.4.5 built plus the four findings of the 0.4.4 retest. Commits `faaacaf` (voice) and the one after it (focus, retry). `make test` (166 tests, 0 failures), `make check`, `make build IDENTITY=-` pass. Not installed, not tried live; findings 1 and 4 need a hand test.

1. Focus loss with Safari. Root cause (from the log): at 15:15:56.186–.190 Safari's client attached, then the Claude app's client attached again within the same millisecond and detached at .190. The 0.4.3 order rule needs the other client to be the attached one and to attach after the target; here the target's client was the last to attach and then detached, so `isTakenOver` was false, and the bounce check said "toggle". Nothing else signals a switch. Fix, as suggested: the front app. `FieldTracker.begin(frontmost:)` remembers the app in front when the dictation began; `isLeftBehind(frontmost:)` is true when another app (not Diva) is in front. The input method asks after every client event and every `NSWorkspace.didActivateApplicationNotification`, decides `toggleWindow` + 10 ms later (so a quick Cmd-Tab and back ends nothing) and sends `focusLost`. A bounce inside one app is unchanged; WoW's toggles never change the front app. The client rules stay as they were. Test: the 15:15:56 client sequence (0.4.3 rule says no, front-app rule says yes), same app, Diva in front, unknown start.
2. "Diver" added to the wake words; "Diver Translation aus" parses as off. The recognizer text is not logged, so I could not confirm from the log that it was "Diver"; the spec says it was. The growing-word test used "Dive", which now grows into "Diver"; it uses "Dove".
3. Residue: the cut was counted in characters of the text when the command matched ("Diva translation aus"); the final text "Diva, translation aus." has one more character before the end of the command, so "s." stayed. `VoiceGate.stripped` now parses the text it is given and returns what follows the command; only a text that no longer parses gets the old cut. Test: the two texts above.
4. noTextField soon after an end. The log shows begin with "field already attached: none" and no attach for the whole wait in both cases; the press after each worked. Root cause not found: macOS did not attach the input method after the source was restored and Diva's selected again within 0.2 and 1.4 s; I have no probe for the IMK side. Mitigation: `FieldRetry.shouldRetry` repeats the retry that existed for the first press since the start (reactivate the app once, poll again) for a press less than 10 s after the last end (and not when the profile reactivates). Tests use the two logged intervals. Costs about half a second more before a refusal in those cases.

# Spec proposals

## Front app as focus signal
- Where: FocusLeavesField
- Proposal: say that the application in front changing away from the dictation's app ends the dictation, besides the field events.
- Reason: client events were not enough twice (14:26 and 15:15 on 30 November).

# Questions

None.

# Worth checking

- By hand: dictate in the Claude app, switch to Safari (click, Cmd-Tab): aborted tone within about 0.2 s, text committed in the Claude field. Dictate in WoW, switch away: the same.
- Risk (decision, open): an app whose text client reports another bundle id than the app in front is not affected (the home app is the front app at the start, not the client's); an app that steals the front for a moment (a system dialog) for longer than 0.16 s ends the dictation.
- Finding 4 by hand: press ⇧F12 twice quickly with a pause under 10 s; if it still refuses, the log line "no field attached at the first dictation since the start or soon after an end" shows the retry ran.
- Input method and app must be the same build.

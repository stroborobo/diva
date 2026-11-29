---
type: report
description: "make install and make uninstall now quit a running Diva the normal way (a running dictation is committed first) and only end it hard after 10 s."
created: 2026-11-29T23:56:18+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 8cb505221216b9b62e161aba2e0614bb89185e4b
agent: claude/claude-sonnet-5-5
---

# Result

`make install` and `make uninstall` now send a running Diva SIGTERM (which it treats like Quit), wait until it has quit, and only after 10 s end it hard. Follow-up to `reports/2026-11-29 2355 diva build - tones and graceful quit.md`; commit `9f5c087`.

Correction of that report: it said the `Makefile` `install` target already did this. It did not. My edit of the `Makefile` was in a command that the environment refused to run, and I did not check the diff afterwards; `4e0f82c` left `install` at `pkill -x Diva` followed at once by `rm -rf`. The README text "Tones and quitting" in that commit described behaviour the Makefile did not have until now.

- `Makefile`: a `QUIT_DIVA` recipe (SIGTERM, a loop of `pgrep -x Diva` every 0.1 s for up to 10 s, then `pkill -9 -x Diva` with a message), used by `install` and `uninstall`. `uninstall` still ends `DivaIME` with a plain `pkill`; the input method holds no dictation of its own that needs a commit.
- Checked: the recipe expands correctly (`make -n` on a copy of the definition, in the scratchpad). Not run against a real Diva, and no install done.

# Spec proposals

None.

# Questions

None.

# Worth checking

- By hand: `make install` while Diva runs: Diva quits through its SIGTERM handler (log line "SIGTERM: quitting like Quit" in `~/Library/Logs/Diva.log`), then the new one opens. During a dictation the text is committed first, which can take a second or two.
- A Diva older than 0.4.0 has no SIGTERM handler and ends at once, so the first install over such a version is still a hard end.

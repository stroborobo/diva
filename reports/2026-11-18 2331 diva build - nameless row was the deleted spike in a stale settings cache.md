---
type: report
description: "Fix run: the nameless row under Input Sources → \"+\" → English was the deleted ime-spike in System Settings' stale input source cache, which also left Diva out; Diva now removes that cache when it lacks Diva, and a headless check renders the sheet's rows."
created: 2026-11-18T23:31:15+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-opus-5-5
---

# Result

The nameless row in System Settings → Keyboard → Text Input → Input Sources → "+" → English was not Diva: it was the deleted ime-spike, listed from a stale cache that also left Diva out. Diva now removes that cache at start when it does not list Diva, and macOS builds a fresh one. Follow-up of `reports/2026-11-18 2312 diva build - input source fixes, name unverified.md`. Commit `c0af182`. `swift test`: 43 pass (3 new). `make install` ran once; the headless check passes after it. System Settings was not opened, and no input source was enabled or switched.

## Root cause (tested)
- The keyboard pane (`KeyboardSettings.appex`) is sandboxed. It reads the input source list from its own cache, `$(getconf DARWIN_USER_CACHE_DIR)com.apple.Keyboard-Settings.extension/com.apple.IntlDataCache.le.kbdx` (with `.le` beside it).
- On this Mac that cache dated from 20:02, when the ime-spike was installed. It listed `de.stroborobo.inputmethod.DivaSpike` at `~/Library/Input Methods/DivaSpike.app`, which was deleted at 21:08, and it had no Diva. macOS did not rebuild it through any of the later installs, registrations and launches of the pane (eleven pane processes between 22:18 and 23:15, including Bo's checks at 23:12 and 23:14).
- Reproduced headlessly: `probe/nameless-row/sheet.swift` loads the sheet's own controller (`IPAddInputSourceSheetController` from IntlPreferences) off screen and fills the rows through the sheet's bindings (`objectValue.localizedInputSourceName`, `objectValue.iconImage`). The window is never shown. Built sandboxed, with a copy of the pane's cache: English row 0 is DivaSpike with empty text and no icon, and Diva has no row. With a fresh cache: row "Diva" with its icon.
- Ruled out as the cause of the missing name, each tested:
  - The Launch Services record: unregistered and re-registered the installed bundle; the row reads "Diva" either way.
  - The nested copy in `/Applications/Diva.app`: Launch Services has no record of it; the pane resolves the installed copy.
  - The lproj strings, CFBundleVersion, Info.plist keys: every name path returns "Diva" (TIS, IntlPreferences, the bundle the pane reads).
  - A stale pane process: Bo's checks ran in pane processes started after the 23:11 install.

## Fix
- `settingsCacheIsStale` (`Sources/DivaCore/IMEInstall.swift`, tested): the pane's cache is stale when it does not contain the installed bundle's path; a missing cache is not stale.
- `InputSource.install` (`Sources/Diva/System.swift`) calls `dropStaleSettingsCache` at every start: when the pane's cache is stale, Diva removes both cache files. The pane builds a fresh list when it next opens. Removing a cache loses nothing; failures are logged, not shown.
- It holds for later cases too: whenever an install or a removal leaves the pane's cache without Diva, the next Diva start clears it.
- `make check-input-source`: builds the sheet probe sandboxed, copies the pane's cache into the probe's cache folder (or, when there is none, lets the probe build the list the pane will build), and exits 1 when Diva has no named row or any row has no name. Before the fix it failed with `rows without a name: de.stroborobo.inputmethod.DivaSpike (en)` and `Diva: no row`; after `make install` it prints `Diva: "Diva"` and `rows without a name: none`.
- The comment at `LSRegisterURL` no longer claims Launch Services is needed for the name; the call stays.

## Hand checks for Bo
1. Diva is already installed and has run with this fix. Nothing to install.
2. Open System Settings → Keyboard → Text Input → Input Sources → Edit… → "+" → English.
3. Expected: a row "Diva" with an icon, and no row without a name.
4. Add "Diva". Expected: it stays in the list; the input menu offers it.
5. If the list shows an entry without a name in the enabled sources (not in the "+" sheet), it is the old "Diva Spike"; remove it with "−". It is still listed as enabled in `com.apple.HIToolbox` preferences, but its bundle is gone.
6. Dictate once into an app that was not running while you added Diva (for example Notes, after quitting and reopening it). Expected: the marked text appears. See *Worth checking* for why.
7. If step 3 fails: run `make check-input-source` in the repo and send its output.

# Spec proposals

None.

# Questions

## Clear other apps' stale input source caches too?
From: `spec/files/Diva - Spec.allium`, input source setup. About 30 apps on this Mac keep their own cache of the input source list from 20:02 (Notes, Mail, Calendar, Safari and others); none lists Diva. I did not check whether an app with such a cache can use Diva after it is enabled; running apps rebuilt their cache when the spike was enabled at 20:02, which suggests enabling refreshes them. Hand check 6 answers it.
- [ ] A: Leave them; only the keyboard pane's cache is cleared (current).
- [ ] B: Diva clears every per-app input source cache in the user cache folder that lacks Diva, at start.

# Worth checking

- Clearing a system component's cache from Diva is a workaround for macOS not rebuilding it; the cache format is undocumented, so the check is a plain byte search for the bundle path. If macOS moves or renames the cache, the fix does nothing silently and `make check-input-source` still shows the real state.
- Scope kept to the keyboard pane's cache (Decision rules: smallest scope); the other apps' caches are the question above.
- `make install` opens Diva, which may have shown its settings window once (the input source is not enabled yet).
- The headless check uses private IntlPreferences classes; if they change, it exits 2 with "the probe needs an update" instead of a wrong answer.
- The ime-spike's `make uninstall` leaves the spike enabled in the HIToolbox preferences; not changed here (outside this task, and changing enabled sources is not allowed in this run).

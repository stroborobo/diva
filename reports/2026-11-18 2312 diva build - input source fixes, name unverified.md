---
type: report
description: "Fix run: Diva no longer calls TISEnableInputSource (it made macOS open System Settings again and again) and no longer replaces or re-registers an installed input method needlessly; the nameless row has a likely cause and two fixes, not verified."
created: 2026-11-18T23:12:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 6dabe41
agent: claude/claude-sonnet-5-5
---

# Result

Fix run after Bo's hand checks 1–2, follow-up of `reports/2026-11-18 2250 diva build - spec 05b5441 followed, hand checks still open.md`. Bugs 2 and 3 have a code cause and a fix; bug 1 (nameless row) has a likely cause and two fixes that I could not verify headlessly. Nothing with a UI was launched, no input source was changed. One Launch Services registration of the already installed `~/Library/Input Methods/DivaIME.app` was done (see 1). `swift test`: 40 pass (10 new), `make build` signs and verifies.

## 1. Row without a name (likely cause, not verified)
- Compared with the ime-spike: the Info.plist differs only in ids and names, same keys (a test now pins them). So no key is missing.
- Found: Launch Services had no record of the installed `DivaIME.app` (`LSCopyDisplayNameForURL` gave -50; `lsregister -dump` had no entry). The spike's bundle had been launched, which registers it; Diva's never was, because selecting the source never worked. I ran `LSRegisterURL` on it once; that succeeded. Diva now does this itself after copying (`InputSource.install`).
- Also added, as a guess: `en.lproj` and `de.lproj` `InfoPlist.strings` with the name (Apple's input methods ship names this way), and a small CFBundleVersion (`261118.2302` instead of a 14-digit number; macOS reads it as dotted integers).
- Another candidate: the earlier test build in the first run registered a variant with an input mode but no mode names; macOS may still hold that. That cache can't be cleared from here.
- Hand check: `make install`, open System Settings → Keyboard → Input Sources → "+" → English. If the row still has no name, log out and in once (clears caches), then look again. Tell me the result.

## 2. System Settings opening again and again
- Found: the only code that opens the Keyboard pane is the button. The repeated opening came from `TISEnableInputSource`, which `ensureReady` called at start and at every re-check (settings window in front, every hotkey): macOS answers noErr, does nothing, and opens System Settings itself (inferred from the code paths; I did not call it again, since it would open the window).
- Fixed: `InputSource.status()` only reads; `TISEnableInputSource` is no longer called anywhere. Installing happens once, at start (`InputSource.install()`).

## 3. Enabled source not staying enabled
- Found: at every start after a rebuild, Diva removed the installed input method, copied it again, terminated the running one and called `TISRegisterInputSource` again (a new build number counted as "older"). That plausibly drops the entry Bo added in Settings.
- Fixed: `imeInstallPlan` (tested) decides: replace files only when the installed version is older (in one step with `replaceItemAt`, not remove-then-copy), register only when macOS does not know the source. Same version and known source: nothing is touched. The old 14-digit version counts as older once, so the first start of this build replaces it.
- Honest limit: I can't tell whether the entry in Bo's Settings was dropped by Diva's re-registration or by the nameless row itself; the fix removes Diva as a cause.

# Spec proposals

None.

# Questions

None. (The first two reports' open questions stand: Telekin's synthetic ⇧F12, and whether WoW's chat field attaches the input method.)

# Worth checking

- Deviation from the spec text "when it is missing or older": none; registering only for unknown sources is a stricter reading of "registers it on start".
- The menu line for a missing input source stays "Eingabequelle fehlt"; the settings window text is unchanged.
- `make install` replaces `/Applications/Diva.app`; the installed IME is updated by Diva at its next start, not by `make install`.
- Not done: no UI check of the name, the settings opening, or enabling (Bo's request).

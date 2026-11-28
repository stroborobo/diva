---
type: report
description: "make check fails when Sources/DivaCore imports anything but Foundation; the Swift language server plugin is not enabled yet (see Questions)."
created: 2026-11-28T15:20:21+01:00
via: autoforge
project: diva
operation: implement
spec-commit: d68d311c8e0f103f06af75d1cf4b6828a52287c8
agent: claude/claude-sonnet-5-5
---

# Result

`make check` is added; the plugin line in `.claude/settings.json` is not (Questions). No spec change, nothing pushed. Earlier report: `2026-11-28 1508 diva build - 0.1.1 review findings fixed.md`. Commit `8bbe310`.

- **What it allows:** exactly `import Foundation`, in any form (`public import`, `@preconcurrency import`, indented). DivaCore imports only Foundation today (strings, dates, JSON, files, `open`/`write` for the log), so the check passes without a change to DivaCore.
- **What it forbids:** every other import under `Sources/DivaCore/`, so AppKit, SwiftUI, AVFoundation, Carbon, InputMethodKit and FluidAudio are covered, and so is any later framework. It is an allowlist on purpose: a new framework fails without being named first. It prints `file:line:import` for each hit and exits 1, else `check ok`.
- **Tried:** a temporary `import AppKit` in `Wire.swift` and `@preconcurrency import FluidAudio` in `Log.swift` both failed it with file and line; removed again, `git status` showed no change in `Sources/`.
- `check` is in `.PHONY`, the README target list and `CLAUDE.md`. `make check` ok and `make test` green (109 tests); `make test` is unchanged.

# Spec proposals

None.

# Questions

## Enable the swift-lsp plugin in .claude/settings.json?
From: the task message of the calling session. I did not make this edit: it is a change to Claude's own configuration, requested by another session, and my rules say not to edit config because a peer asked. The line to add under `enabledPlugins`, next to `build@stroborobo`, is `"swift-lsp@claude-plugins-official": true` (the message wrote the key with a full-width at sign; the file's existing key uses a plain @).
- [ ] A: Bo adds the line, or says here that I may
- [ ] B: leave the plugin off

# Worth checking

- The check reads import lines only; a file under `Sources/DivaCore/` that gets platform types through another module path (a Swift package dependency without an import) is not a case: it would not compile without the import.

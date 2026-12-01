---
type: report
description: "Repo hygiene: the accidentally committed .direnv/ cache is removed from the repo and ignored; no app change, version stays 0.4.9."
created: 2026-12-01T11:25:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 1bc5dce5c4fe6a8628c55ec6f181d8e972bcd95e
agent: claude/claude-sonnet-5-5
---

# Result

The repo no longer tracks `.direnv/`, and `.gitignore` keeps it out; the app and its version (0.4.9) are unchanged.

- `git rm -r .direnv` removed the 5 tracked files; the directory is also gone from disk.
- `.gitignore` gained `.direnv/`.
- `make test` (191 tests, 0 failures) and `make check` (`check ok`) are green.
- No history rewrite, no push: the files stay in older commits on GitHub; the next normal push removes them from the tip. They held only nix store links and a devshell env dump, no secrets.
- Checked `git ls-files` once (outside `spec/` and `reports/`): no other build product, cache or local-only file. `.build/`, `build/`, `testdata/` and `.DS_Store` are not tracked and are already ignored.

# Spec proposals

None.

# Questions

## Keep the local marketplace path in `.claude/settings.json`?
From: repo hygiene task. `.claude/settings.json` (written and hash-tracked by `autoforge update`) names `/Users/bo/src/stroborobo/agent-skills` as a directory marketplace, a path nobody else has. Not changed, as the task said.
- [ ] A: Leave it; the file belongs to Autoforge
- [ ] B: Change it at the Autoforge source so that the generated file holds no local path

# Worth checking

- `asr-bench/` and `probe/` are tracked on purpose (benchmark tooling, "nothing you try is thrown away"); left alone.
- Doubtful, not changed: `reports/` and `spec/` snapshots were not scanned for local paths, as they are written by other processes.

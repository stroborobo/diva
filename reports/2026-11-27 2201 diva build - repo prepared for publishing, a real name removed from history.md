---
type: report
description: "Repo prepared for a public GitHub repo: ISC license, README without vault reference and with a license section, a real name removed from the whole history."
created: 2026-11-27T22:01:00+01:00
via: autoforge
project: diva
operation: implement
spec-commit: 8e193b26bca696cec7b0ae1f1381ded96ad048e2
agent: claude/claude-sonnet-5-5
---

# Result

Follow-up run, no spec change: the repo is ready to publish; nothing was pushed and no GitHub repo exists. Earlier report: `2026-11-19 2343 diva build - profile keys chosen from a menu with F13 to F20.md`.

- `LICENSE`: ISC, "Copyright (c) 2026 Bo".
- A real first name replaced by the invented name "Thorwin" in `asr-bench/refs.txt`, `words-test.txt`, `words-alias.txt` (same name in all three, so scoring still matches). Removed from all history with `git filter-repo --replace-text` (old name to "Thorwin", all blobs, so the earlier paths of `refs.txt`, `words-*.txt`, `score.py` are covered). a grep for the old name over `git log --all -p` finds 0 hits; no file name contained it either.
- `README.md`: vault sentence removed; `~/src/stroborobo/wow-addons` replaced by a link to https://github.com/stroborobo/wow-addons; new section *License*. `reports/`, `tasks/`, `spec/`, `.claude/settings.json` untouched.
- Licenses checked at the source: FluidAudio Apache-2.0 (GitHub license API); WhisperKit MIT (LICENSE file; used by `asr-bench` only); swift-argument-parser Apache-2.0 (GitHub license API; transitive); Parakeet TDT 0.6B v3 CC BY 4.0 (Hugging Face model tags of NVIDIA's model and of FluidInference's Core ML conversion). The README table notes which is where.
- All commits were rewritten (61, all new hashes). Backup outside the repo, in `~/Documents/diva history before publishing/`:
  - `diva-before-publishing.bundle` (old history, verified)
  - `commit-map.txt` (old → new hash)
  - `old-hashes.txt` (all old commits)

# Spec proposals

None.

# Questions

None.

# Worth checking

- Replacement name "Thorwin" (invented) instead of dropping the line: keeps the test set the same size.
- Not changed, only found:
  - Every commit has author `Bo <bo@kbct.de>` (a real email address in the public history).
  - `.claude/settings.json` holds the absolute path `/Users/bo/src/stroborobo/agent-skills` and the private marketplace `stroborobo`.
  - `spec/files/Diva - Spec.allium` mentions the vault twice (kept as decided).
  - `README.md` has a German heading *Entscheidungen* while the rest is English.
  - `reports/` and `tasks/` are kept as decided; reports are German/English process notes, not read in full for personal content beyond the greps above (no emails, no `/Users/bo`).
  - `Makefile` signs with the generic identity "Apple Development" (no team id found).
- The filter-repo run used `--force` because the repo is not a fresh clone; the bundle above is the safety copy. The bundle also contains the pre-rewrite rename commit, so it must never be published.

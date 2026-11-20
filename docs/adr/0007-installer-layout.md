# 0007 Installer layout and safety

Status: accepted (2026-11-19)

## Context
The kit must be installable into existing repos on Linux and Windows without Node/Python (ADR 0003), without clobbering project files.

## Decision
- Kit runtime lives in the target's `.sdlc/` (gates, hooks, policy, platform adapter, templates, VERSION); gate output goes to `.sdlc/out/` (git-ignored).
- Three file classes: **managed** (`.sdlc/` kit files, tracked in `.sdlc/MANIFEST` by SHA-256), **config** (`profiles.yml`, copied once), **project** (AGENTS.md, templates, CODEOWNERS: created only if absent, never overwritten).
- Re-running `init` updates a managed file only if it is unmodified; modified files are kept (even when `MANIFEST` is missing) and `check` fails on any drift. This is drift detection, not tamper-proofing: the control is CODEOWNERS review of `.sdlc/` (checked) plus server-side rules. Restore via `init --force` in a reviewed PR.
- Never write through symlinks/junctions. `config` and `profiles.yml` are not hash-tracked; `check` prints their security-relevant values (license opt-out, profile, break-glass users, agent accounts).
- CODEOWNERS is created only when `--owners` is given (no placeholder owners). LICENSE gate opt-out is explicit (`--license none`, stored in `.sdlc/config`).
- Existing `core.hooksPath` is never overwritten. `.sdlc/.gitattributes` forces LF (CRLF breaks sh).
- `sdlc.sh` and `sdlc.ps1` implement the same behavior and manifest format; gates and the platform adapter stay in sh (Git for Windows provides it).

## Consequences
Two installers to keep in parity (harness greps the shared flags/tokens only; `tests/installer.ps1` covers a subset of the scenarios in `tests/installer.sh`). `sdlc.ps1` verified on Windows PowerShell 5.1 and PowerShell 7.6; symlink refusal untested there.

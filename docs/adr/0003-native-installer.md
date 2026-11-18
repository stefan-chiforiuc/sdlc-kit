# 0003 Native installer, Linux and Windows

Status: accepted (2026-11-18)

## Context
Some companies block Node and Python. Targets: Linux and Windows.

## Decision
- Installer ships as `sdlc.sh` (POSIX sh/bash) and `sdlc.ps1` (PowerShell 5.1+, which Windows includes).
- No runtime beyond git and the shell; platform APIs are called with `curl` / `Invoke-RestMethod`. A vendor CLI (e.g. `gh`) is optional.
- Both scripts stay thin: they copy/merge files and call adapters. Decision logic lives in declarative data (`policy/`, YAML/JSON) and in CI, not duplicated in two scripts.
- Same commands and behavior on both: `init`, `apply`, `check`, with `--dry-run`.
- macOS works via `sdlc.sh` but is not a tested target yet.

## Consequences
Two scripts to keep in parity; a shared test suite runs the same scenarios on both.

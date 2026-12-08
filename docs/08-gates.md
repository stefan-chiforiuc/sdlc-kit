# Gates (Phase 2)

Run from a project root: `sh core/gates/run.sh` (`SDLC_STRICT=1` for release/CI).
Exit codes per gate: 0 pass, 1 fail, 3 enhanced tool missing (WARN, or FAIL when strict).

| Gate | Baseline (no tools) | Enhanced |
|---|---|---|
| secrets | key/token patterns in tracked files | gitleaks |
| sast | no pipe-to-shell / `eval` in scripts and workflows | semgrep |
| deps | CI actions pinned to full commit SHA | osv-scanner |
| license | LICENSE file present | - |
| sbom | - | syft -> `.sdlc/out/sbom.cdx.json` |

- `core/hooks/pre-push` runs all gates before any push (works without hosted CI).
- Result line is saved in `.sdlc/out/attestation` (evidence, not proof).
- CI outage: check status `unavailable` needs a strict PASS attestation for the head SHA (not waived by break-glass), plus human approvals, and is audited (ADR 0005).
- Limits: baseline secrets scan covers tracked files and HEAD, not history; a human can skip `pre-push` by skipping hooks or point it elsewhere via `SDLC_GATES`; agents are blocked from both by the guard hook.
- Windows: gates run under sh (Git for Windows); installer in docs/10 (PowerShell script verified on Windows PowerShell 5.1 and PowerShell 7.6).
- CI runs the gates strict (`strict-gates` job in `harness.yml`): scanners come from `tools/get-scanners.sh` (pinned, docs/04); semgrep uses `SDLC_SEMGREP_ARGS="--config p/default --metrics=off"` (the default `--config auto` needs metrics on). osv-scanner exit 128 (no manifests) passes, so on a repo without manifests (this one) the osv check scans nothing.
- Reviewed false positives: `.gitleaksignore` lists three fake test credentials in old commits (fingerprints, history stays untouched); `# nosemgrep: ...ifs-tampering` marks the five places where POSIX sh sets `IFS` and restores it (no arrays in sh). Add entries only after a human has looked.
- Add a gate: drop `name.sh` in `core/gates/`, add it to the list in `run.sh`, add a test in `tests/gates.sh`.

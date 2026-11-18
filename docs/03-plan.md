# Plan

## Phases (each ends in a small, reviewed, merged PR set)

| # | Phase | Deliverable |
|---|---|---|
| 0 | Foundations | Docs, principles, ADRs (this commit) |
| 1 ✅ | Core policy pack | `AGENTS.md` template, PR/issue templates, CODEOWNERS template, pre-commit (gitleaks, lint), commit/PR lint, `policy/` (OPA/Conftest rules, e.g. "agents cannot be sole approver", protected paths) |
| 2 | CI gates | Reusable workflows: secrets, SAST (Semgrep/CodeQL), dependency scan + review, SBOM, license check, tests hook per stack |
| 3 | GitHub adapter | `sdlc apply` script: sets rulesets, required checks, required human review, code owners, environments with required reviewers, restricted agent token scopes; drift check |
| 4 | Agent adapters | Claude Code (`CLAUDE.md` -> imports `AGENTS.md`, hooks, permission allow/deny list), then Copilot/Cursor/Codex pointers |
| 5 | Installer | Native `sdlc.sh` + `sdlc.ps1` (ADR 0003): `init`, `apply`, `check`, `--dry-run`; non-destructive merge |
| 6 | Generator | Agent skill that inspects a repo and proposes tailored config as a PR |
| 7 | Release & audit | Signed artifacts, provenance (SLSA/Sigstore), agent action log, Scorecard in CI |
| 8 | Other platforms | GitLab/Azure DevOps adapters |

Each phase closes only when the harness (`tests/run-all.sh`) passes.

## Gate model (same for all authors)
1. Local: pre-commit (secrets, format).
2. PR: required CI checks + policy checks.
3. Review: 2 human approvals (`team`=2, `small`=1 non-author, `solo`=1 + delay; ADR 0002/0004); CODEOWNERS for sensitive paths; agent approvals do not count.
4. Merge: protected branch, no bypass, linear history, signed commits optional.
Emergency: recorded, human-only break-glass (ADR 0004).
5. Release: protected environment, human approver, provenance attached.

## Open questions
- CI unavailable (credits/outage): local pre-push fallback, and record merges made without green checks as break-glass?
- Break-glass: confirm follow-up window (3 working days) and who may be on the list.
- Which stack presets (if any) beyond core, and when?
- Pin policy for third-party actions/tools (SHA pinning, update cadence).

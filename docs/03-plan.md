# Plan

## Phases (each ends in a small, reviewed, merged PR set)

| # | Phase | Deliverable |
|---|---|---|
| 0 | Foundations | Docs, principles, ADRs (this commit) |
| 1 | Core policy pack | `AGENTS.md` template, PR/issue templates, CODEOWNERS template, pre-commit (gitleaks, lint), commit/PR lint, `policy/` (OPA/Conftest rules, e.g. "agents cannot be sole approver", protected paths) |
| 2 | CI gates | Reusable workflows: secrets, SAST (Semgrep/CodeQL), dependency scan + review, SBOM, license check, tests hook per stack |
| 3 | GitHub adapter | `sdlc apply` script: sets rulesets, required checks, required human review, code owners, environments with required reviewers, restricted agent token scopes; drift check |
| 4 | Agent adapters | Claude Code (`CLAUDE.md` -> imports `AGENTS.md`, hooks, permission allow/deny list), then Copilot/Cursor/Codex pointers |
| 5 | Installer | `sdlc init` detects stack, merges files non-destructively, dry-run + diff |
| 6 | Generator | Agent skill that inspects a repo and proposes tailored config as a PR |
| 7 | Release & audit | Signed artifacts, provenance (SLSA/Sigstore), agent action log, Scorecard in CI |
| 8 | Other platforms | GitLab/Azure DevOps adapters |

## Gate model (same for all authors)
1. Local: pre-commit (secrets, format).
2. PR: required CI checks + policy checks.
3. Review: human approval required; CODEOWNERS for sensitive paths; agent approvals do not count.
4. Merge: protected branch, no bypass, linear history, signed commits optional.
5. Release: protected environment, human approver, provenance attached.

## Open questions
- Should agent-authored PRs get an extra label/check (audit only, no extra rules)?
- Minimum human approvals: 1 default, 2 for protected paths?
- Is a solo-maintainer mode needed (human self-approval only with a delay)? Default: no.
- Windows support for the installer, or bash + PowerShell later?
- Installer language: shell only, or Python/Node CLI?

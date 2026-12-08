# Plan

## Phases (each ends in a small, reviewed, merged PR set)

| # | Phase | Deliverable |
|---|---|---|
| 0 | Foundations | Docs, principles, ADRs (this commit) |
| 1 ✅ | Core policy pack | `AGENTS.md` template, PR/issue templates, CODEOWNERS template, pre-commit (gitleaks, lint), commit/PR lint, `policy/` (OPA/Conftest rules, e.g. "agents cannot be sole approver", protected paths) |
| 2 ✅ | Local-first gates | Native gate scripts (secrets, SAST, deps, license, SBOM), pre-push hook, CI outage policy (ADR 0005); CI only calls them |
| 3 ✅ | GitHub adapter | `apply.sh plan/apply/check`: ruleset per profile, agent-no-admin and drift check, audit issues (ADR 0006); deployment environments with required human reviewers (ADR 0010) |
| 4 ✅ | Agent adapters | Honest control contract (ADR 0008); Claude Code guard/settings/skills/reviewer (tested), Copilot/Cursor/Codex pointers (no client-side controls claimed) |
| 5 ✅ | Installer | `sdlc.sh`: 105 checks (passes on Linux in the harness, 2026-12-08; Git Bash on Windows, 2026-11-20: 98 pass, 7 symlink/python3 checks fail there for environment reasons); `sdlc.ps1` verified on Windows PowerShell 5.1 and PowerShell 7.6 (59 tests each) (ADR 0003, 0007): `init`, `check`, `--dry-run`, non-destructive, tamper detection |
| 6 | Generator | Agent skill that inspects a repo and proposes tailored config as a PR |
| 7 ✅/⚠ | Release & audit | Native OpenSSH-signed releases, self-attested provenance, human-only by key custody, verify, agent audit hook + report (ADR 0009). Deferred: Sigstore/SLSA L3 (CI), Scorecard, log shipping |
| 8 | Other platforms | GitLab/Azure DevOps adapters |
| 9 | Agent team | Front desk + orchestrator, roles/lanes/specialists in `core/team/`, graph (consult, blackboard), budgets (ADR 0011). PRs: core, Claude Code roster + spawn hook, specialists, installer |

Each phase closes only when the harness (`tests/run-all.sh`) passes.

## Gate model (same for all authors)
1. Local: pre-commit (secrets, format).
2. PR: required CI checks + policy checks.
3. Review: 2 human approvals (`team`=2, `small`=1 non-author, `solo`=1 + delay; ADR 0002/0004); CODEOWNERS for sensitive paths; agent approvals do not count.
4. Merge: protected branch, no bypass, linear history, signed commits optional.
Emergency: recorded, human-only break-glass (ADR 0004).
5. Release: protected environment, human approver, provenance attached.

## Open questions
- Gates not yet applied anywhere. The repo is public as `stefan-chiforiuc/sdlc-kit` (2026-12-08, MIT) and GitHub's rulesets endpoint now answers 200 (it was a 403 plan limit while private, ADR 0013). Next, human steps in order: (1) confirm the `harness` workflow is green on the public repo (the ruleset requires that check); (2) `plan` with `SDLC_PROFILE=solo`; (3) `apply --yes` with an admin token; (4) `check` (`SDLC_NO_AGENTS=1 SDLC_NO_DEPLOY=1` until an agent account or deploy exists). Linear history then means squash or rebase merges only.
- Windows: `tools/get-opa.ps1` so `tests/run-all.sh` can run on Windows; test `sdlc.ps1` symlink refusal (needs Developer Mode).
- Phase 7 deferred items: Sigstore/SLSA L3 builds and OpenSSF Scorecard (need CI/network; Scorecard output schema unverified), shipping the agent audit log to a central store, running release scripts on Windows.
- Deploy-target adapters (OIDC, cloud/k8s checks) on top of environments, strict CI scanners, live end-to-end test of the Claude guard in a real session, verify Cursor/Codex instruction formats when docs are reachable.
- Strict mode in CI needs gitleaks/semgrep/osv-scanner/syft installed and pinned (verify-tool).
- Break-glass: confirm follow-up window (3 working days) and who may be on the list.
- Which stack presets (if any) beyond core, and when?
- Pin policy for third-party actions/tools (SHA pinning, update cadence).
- Guard false positive, not fixed (`--` after `remote` is a real bypass if skipped): `git log --grep remote -- rm` is blocked.
- Isolation (ADR 0012): run agents in a devcontainer or the Claude Code sandbox (WSL2) as the real boundary; the regex guard is frozen as a speed bump. Deferred, needs a human decision on tooling.
- Guard follow-ups (human): X1 quote/backslash splitting of verbs and paths (`r''m`, `.s''dlc`); X2 PowerShell tool unhooked (settings match only Bash; verify, then wire); X3 exfiltration by `git push <url> <branch>`. X1 also covers the backslash-escaped `find . \-fprint .sdlc/x`, still allowed, and two encoded-pwsh gaps: a quoted `|`, `;` or `&` before the option (`pwsh -wd "a|b" -enc <b64>`) and split-quoted option words (`-e"nc"`). Known false positive: a commit message holding pwsh plus an en dash is blocked. Pending human step: sync the live repo guard `.claude/hooks/guard.sh` (and `spawn.sh`) with the adapter copies, plus the `.claude/agents` copies (auditor, developer, orchestrator, tester, via `sh tools/sync-dogfood.sh` after merge) and the hand-applied `.claude/agents/gate-reviewer.md` (docs/15-first, 2-round cap, whole-class enumeration).
- sync-dogfood follow-ups (gate round 2, not fixed): G1 the refusal check `git diff --quiet <default> -- adapters/agent/claude-code` ignores untracked files, so a new unreviewed agent .md would install; also fail on `git ls-files --others --exclude-standard -- <dir>`, plus a test. G2 it compares against local main, not origin/<default>. G3 the stale and collision tests in `tests/toil.sh` assert only a non-zero exit; grep stderr for the reason.

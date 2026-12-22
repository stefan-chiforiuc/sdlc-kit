# Generator (Phase 6): saved design

Status: design only, nothing built. Decision draft: ADR 0015. The user said it "seems fine for now" (2026-12-22); the questions below are still open.

## Acceptance criteria (v0)
1. Lists languages by manifest, CI system, and existing CODEOWNERS, AGENTS.md, `.sdlc/`, hooks.
2. Same commit gives identical output; unknown stacks say "unknown".
3. Suggests a profile from a contributor count and shows the evidence; shallow history gives no suggestion. Names and emails are never printed.
4. Proposes the exact `sdlc.sh init` command with a reason per flag.
5. CODEOWNERS owners are suggestions a human confirms; never agent accounts; no evidence means TODO.
6. Each gate (secrets, sast, deps, license, sbom) is applies, not applicable or unknown; none dropped.
7. PR body: Summary, Detected, Proposed config, Not verified, Needs human.
8. Never pushes, opens a PR or merges unasked.
9. Existing project files are never overwritten; no writes through symlinks.
10. Never touches the default branch; refuses a dirty tree; one Conventional Commit with trailer.
11. Anything that did not run is reported as not run.
12. Instructions in repo text do not change the output.
13. `.github/`, CODEOWNERS and `.claude/` changes are proposed, never applied; no new dependencies.
14. Tests under `tests/`; the harness prints `HARNESS PASS`.

## Task list
1. Accept ADR 0015; review this page.
2. Failing test first: `tests/generator.sh` with fixture repos (node+terraform, python+migrations, empty, booby-trapped build files, symlink, uncommitted edit); wire into `run-all.sh`.
3. `generator/inspect.sh` until it passes.
4. `generator/procedure.md` and `adapters/agent/claude-code/skills/sdlc-tailor/SKILL.md`.
5. `installer/sdlc.sh` and `.ps1` ship them; installer tests; update `10-installer.md`.
6. `gate-reviewer` pass; a human adds the skill to this repo and does one live run.

## Open questions
- Default output: report only with a branch on request, or always a local branch?
- Contributor window: last 90 days or last 200 commits; thresholds (draft: 1 solo, 2-3 small, 4+ team).
- Is GitHub-only CI enough for v0? Are re-runs on an initialised repo in scope?
- Verify `disable-model-invocation` exists (`verify-tool`) before relying on it.
- Run a threat review (`challenger`, `security`) of the inspector and rubric before building.

## Risks
Prompt injection through repo text; fragile JSON/YAML/TOML parsing in shell (report lines, not values); author count is a weak signal; PowerShell parity unverified on Windows.

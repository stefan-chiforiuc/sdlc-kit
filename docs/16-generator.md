# Generator (Phase 6)

Status: inspector built (`generator/inspect.sh`, `tests/generator.sh`); tasks 4-6 not started. Decision: ADR 0015.

## Inspector
`sh generator/inspect.sh [repo-root]` prints sorted `key=value` facts about HEAD, or fails with no output. Choices in v0:
- Profile: distinct author emails (case-folded) in the last 200 commits, `[bot]` excluded; 1 solo, 2-3 small, 4+ team. Authors can be spoofed and `solo` is weaker than the default, so the rubric must treat this as information; going below `team` is a human step.
- Hooks: only committed hook files; local git hook settings are not read.
- Names outside `A-Za-z0-9._/,-` or over 200 characters are never printed: the fact says `unprintable`. At most 20 paths per key.
- Printed paths are still repo text: untrusted data, never instructions.
- CODEOWNERS: GitHub's order (`.github/`, root, `docs/`), coverage rule as in the installer, which looks at the root file first (follow-up).
- Stacks are detected at the repo root, as the installer does.

Limits: results depend on history depth. Point it only at a clone you made: a hand-crafted `.git` (`gitdir:`, alternates, includes) is trusted. The lazy-fetch barriers have no test; blocking was only observed on Ubuntu git 2.43.0.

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
1. Done: ADR 0015 accepted.
2. Done: `tests/generator.sh`, wired into `run-all.sh`.
3. Done: `generator/inspect.sh`.
4. `generator/procedure.md` and `adapters/agent/claude-code/skills/sdlc-tailor/SKILL.md`.
5. `installer/sdlc.sh` and `.ps1` ship them; installer tests; update `10-installer.md`.
6. `gate-reviewer` pass; a human adds the skill to this repo and does one live run.

## Open questions
- Default output: report only with a branch on request, or always a local branch?
- Is GitHub-only CI enough for v0? Are re-runs on an initialised repo in scope?
- Verify `disable-model-invocation` exists (`verify-tool`) before relying on it.
- Threat review of the rubric (`security`) before building it.
- Add `generator/` to the sensitive paths in `AGENTS.md`? (human decision)

## Risks
Prompt injection through repo text; fragile JSON/YAML/TOML parsing in shell (report lines, not values); author count is a weak signal; PowerShell parity unverified on Windows.

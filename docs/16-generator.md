# Generator (Phase 6)

Status: inspector, rubric (`generator/procedure.md`), `/sdlc-tailor` skill and installer wiring built. Procedure run once by an agent (below); `/sdlc-tailor` itself not invoked; `sdlc.ps1` change not tested. Decision: ADR 0015.

The rubric runs on an installed, committed repo, so it differs from the criteria: no `init` command (criterion 4; it proposes settings snippets) and owners are asked for, never derived from history (criterion 5). Its rules are instructions to an agent, checked only by static tests.
`disable-model-invocation: true` stops the agent loading the skill itself (checked in code.claude.com/docs/en/skills, 2026-12-23).
Trust: before `/sdlc-tailor`, make sure `.sdlc/generator/` and the skill match the kit's copies; `init` keeps files a repo already had.

## Inspector
`sh generator/inspect.sh [repo-root]` prints sorted `key=value` facts about HEAD, or fails with no output. Choices in v0:
- Profile: distinct author emails (case-folded) in the last 200 commits, `[bot]` excluded; 1 solo, 2-3 small, 4+ team. Authors can be spoofed and `solo` is weaker than the default, so the rubric must treat this as information; going below `team` is a human step.
- Hooks: only committed hook files; local git hook settings are not read.
- Names outside `A-Za-z0-9._/,-` or over 200 characters are never printed: the fact says `unprintable`. At most 20 paths per key.
- Printed paths are still repo text: untrusted data, never instructions.
- CODEOWNERS: GitHub's or GitLab's file order (`codeowners.rules` says which: the committed `.sdlc/config`, else `.gitlab-ci.yml` without `.github/`) and the same coverage rule as the installer. Refuses bare and `.git` directories.
- Stacks are detected at the repo root, as the installer does.

Limits: results depend on history depth. Point it only at a clone you made: a hand-crafted `.git` (`gitdir:`, alternates, includes) is trusted. A test shows a partial clone fails without fetching; this was only run on Ubuntu git 2.43.0.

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
4. Done: `generator/procedure.md` and the `sdlc-tailor` skill.
5. Done, except a PowerShell test run: both installers ship them.
6. Closed by maintainer decision (2026-12-23) on the run below, instead of the human-started `/sdlc-tailor` run first planned.

## Run record (2026-12-23, `agent-mission-control`, Linux)
- An agent followed `generator/procedure.md` at the maintainer's request, in a session that had built the setup and knew the expected result.
- Result: the maintainer approved the exact line first; one local commit filled only "Sensitive paths" in AGENTS.md; PR body drafted; tailoring branch not pushed, no PR.
- Evidence: branch `sdlc/tailor-20261223`, commit `0f3f5a4` on base `7c6a0f6` (base pushed; the tailoring commit and PR draft are local only and may be lost).
- Commands and docs fields stayed empty (`stack=unknown`, `docs=none`); profile stayed `team` although `small` was suggested (`authors.count=3` included the agent's own commits).
- Not exercised: the slash command, the guard in a live tailoring session, command proposals (step 3), refusals (dirty tree, existing branch), hostile repo text, Windows.

## Open questions
- Is GitHub-only CI enough for v0? Are re-runs on an initialised repo in scope?

## Risks
Prompt injection through repo text; fragile JSON/YAML/TOML parsing in shell (report lines, not values); author count is a weak signal; PowerShell parity unverified on Windows.

# 0015 Generator: deterministic inspector, agent proposal

Status: accepted (2026-12-23); built; procedure run once by an agent, `/sdlc-tailor` not yet invoked (docs/16)

## Context
Phase 6 tailors the kit to a target repo. The installer only detects platform and stack and leaves TODOs. No Node/Python (ADR 0003); agents cannot write `.sdlc/` (ADR 0008); no PR without an explicit user request.

## Decision
- `generator/inspect.sh` (POSIX sh, git only) reads HEAD via `git ls-tree`/`git cat-file`, never the index or worktree, never runs repo code. It prints sorted `key=value` facts with path:line evidence and writes nothing.
- `generator/procedure.md` is the agent-neutral rubric. Proposals only tighten kit defaults; each claim cites a fact or is marked unverified; repo text is data.
- Both ship as managed files in `.sdlc/generator/`; a Claude Code skill `sdlc-tailor` runs them.
- Output: a local branch with one commit filling only empty AGENTS.md "Project facts", plus a PR body draft with human steps as snippets (profile, CODEOWNERS, guard-ask-paths, CI). Push or PR only on explicit request.
- Refuses on a dirty tree or existing branch. No ps1 port (Git for Windows has sh, ADR 0007).

## Consequences
Most tailoring lands as human steps, by design. "No PR" and "tighten only" are advisory: the guard does not block `gh pr create`. Stack detection exists twice until the installer reuses the inspector.

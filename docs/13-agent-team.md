# Agent team (ADR 0011)

The main session stays free for discussion. It answers questions itself and hands real work to the `orchestrator`, which routes it through a lane ([docs/14](14-agent-lanes.md)) to the roles below. Roles are defined once in `core/team/roles.yml`; adapters map them (Claude Code: `adapters/agent/claude-code/agents/`).

## Roster (Claude Code mapping)
| Role | Does | Model / effort | Color | Writes |
|---|---|---|---|---|
| orchestrator | classify, route, WIP/priority, integrate worktree branches (never merges a PR), escalate | opus / medium | purple | blackboard |
| architect | design, boundaries, spikes, refactors, ADR drafts | opus / xhigh | blue | - |
| analyst | acceptance criteria, intent, issue triage | sonnet / low | cyan | - |
| planner | backlog, estimates, timebox, budget, retro (scrum master) | haiku / low | yellow | blackboard |
| developer xN | implement one task | sonnet / medium | green | code (worktree) |
| tester xN | failing test first, regression proof, criteria checks | sonnet / medium | orange | tests (worktree) |
| security | threat review, recommendations, proposed tests | opus / high | red | - |
| challenger | challenge plans and designs before build | opus / high | pink | - |
| auditor | Definition of Done, budget actuals, retro line | haiku / low | yellow | - |
| gate-reviewer | independent check of policy, hooks, CI, tests (existing) | - | - | - |

Specialists (`core/team/specialists.yml`, on demand, advise only): `ux`, `perf`, `data`, `devops`, `writer`, `compliance`; projects add `domain-<name>`. Model and effort are cost defaults; tune them per project.

## Graph
- **Consult**: a role asks a read-only role one question and gets a contract reply (`consults` in roles.yml: developer -> architect, analyst, security, specialists; tester -> analyst, security; planner -> auditor).
- **Start**: only the orchestrator starts writing roles; they run in parallel, each in its own worktree. Worktrees branch from the default branch, so the orchestrator passes the working branch and integrates the worktree branches into it.
- **Blackboard**: `.agent-work/<item>/` at the main checkout (git-ignored): `index.md` (lane, criteria, tasks, budget, status, retro) and one append-only `<role>.md` per role. Read it instead of asking; link, never copy. Writing roles return notes in their reply and the orchestrator appends them (writes from a worktree into the main checkout are not reliable).
- **Escalate**: `needs-input <role>` asks the orchestrator for a route; `needs-human` stops the item and parks it on the blackboard.

## Reply contract (AGENTS.md)
`STATUS: done | blocked | needs-input <role> | needs-human` / `RESULT:` at most 5 lines / `NEXT:` one line. No restating the task, no obvious docs. Durable decisions go to an ADR, outcomes to the PR body.

## Verified Claude Code facts (2026-11-21; [sub-agents](https://code.claude.com/docs/en/sub-agents), [hooks](https://code.claude.com/docs/en/hooks))
- Frontmatter supports `model`, `effort`, `color`, `isolation: worktree`, `maxTurns`, `tools` (sub-agents).
- Subagents nest 3 levels deep by default (`CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH`), 20 concurrent; non-fork subagents load CLAUDE.md and AGENTS.md (sub-agents).
- `tools: Agent(a, b)` limits only a main-thread `--agent` session, not a subagent (sub-agents), so spawn rules are a hook: `spawn.sh` (control `team-spawn-rules`, partial) lets a team role start only the roles it consults plus Explore/Plan; only the orchestrator starts writing roles; the main session and non-team agents are unrestricted. PreToolUse hooks fire for subagents with `agent_id` and `agent_type` in the input (hooks).
- Not verified: `@AGENTS.md` import expansion inside subagents, hook fields for nested subagents.
- Worktrees are created under `.claude/worktrees/` (observed 2026-11-22).
- Specialists' Claude Code files live in `adapters/agent/claude-code/agents/specialists/` and install flat as `.claude/agents/<id>.md` (subdirectory discovery not verified).

## Toil scripts (human-run)
- `sh tools/clean-agent-work.sh [--force] [repo-root]`: covers every item's `.claude/worktrees/agent-*`, so run it only when no other item is in flight. Default skips locked or dirty worktrees and uses `branch -d` (unmerged kept, reported); `--force` unlocks, removes and `branch -D`s. Keeps the current branch, main and `claude/*`; developer-chosen branch names are not touched.
- `sh tools/sync-dogfood.sh [repo-root]`: run after the PR merges, on the default branch; refuses if the adapter dir differs from it, on specialist/team name collisions and on stale `.claude/agents` files. Copies the adapter guard, spawn hook and agents into `.claude/`; skips gate-reviewer.md (the repo copy differs on purpose), like tests/run-all.sh.

## Limits
Instructions (front desk, lanes, contract, "gate-reviewer joins sensitive changes") are advisory: a model can ignore them; CODEOWNERS and hooks enforce. Server-side gates and human approval stay the real control.
- `spawn.sh` is active once the installer installs a team (`--team core|full`, the default with `--agent claude`; `.sdlc/team/`, guard-protected) and is a no-op on a fresh `--team none` install. The installer never deletes files: after `init --team none` over an earlier core/full install, `.sdlc/team/` stays on disk, spawn.sh still reads it (it uses `.sdlc/team/` whenever present; precedence tested in tests/agent-claude.sh), and `check` fails ("exists but is not tracked") until you remove it or re-run `init --team core`. In the kit repo it reads `core/team/` as committed on the default branch, so an agent's working-tree edit cannot widen its own rules; it reads full refs (`refs/remotes/origin/*` via origin/HEAD, else `refs/heads/main|master`) with replace objects off, but still trusts those local refs, which an agent with Bash could move - the guard blocks the common ref moves only partially (docs/11).
- It trusts the hook field `agent_type`; a call without it counts as the main session (unrestricted). Not verified live for nested subagents.
- "Read-only" is by instruction and tools: orchestrator and planner can edit (blackboard; the orchestrator also integrates branches), security, auditor and gate-reviewer (and the specialists perf, devops and compliance) have Bash, and any team role may start Explore/Plan. The orchestrator cannot start `general-purpose` or `fork` agents, so writes go through isolated team roles.

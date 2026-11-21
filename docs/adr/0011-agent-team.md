# 0011 Agent team: front desk, orchestrator, lanes

Status: accepted (2026-11-21)

## Context
One agent doing everything mixes discussion with execution and spends the strongest model on routine work. Real teams split roles, route work by type, consult each other and work in parallel within a budget.

## Decision
- The main session is a front desk: it answers simple questions and delegates real work to an `orchestrator`.
- Roles, lanes and specialists are tool-agnostic data in `core/team/` (`roles.yml`, `lanes.yml`, `specialists.yml`); adapters map them to agents. Lean core roster with merged duties; specialists only on demand.
- Lanes, not one pipeline: the orchestrator classifies each request (question, task, ready, feature, spike, refactor, bug, critical, upgrade, migration, infra, incident, perf, release, security, review, rework, triage). Re-routing and a rework cap are part of the model.
- Graph: read-only roles may be consulted directly; only the orchestrator starts writing roles, which run isolated (worktree) and in parallel. A per-item blackboard (`.agent-work/<item>/`, git-ignored) replaces messages and duplicated notes; writing roles report through the orchestrator.
- Budget per item (agents, parallel writers, minutes, tool calls) set by the planner; the auditor compares actuals from the audit log (per-agent once it records `agent_type`, PR 2). Overrun stops and asks the human.
- Fixed reply contract (STATUS / RESULT / NEXT), written once in AGENTS.md.
- Claude Code: nested subagents, not the experimental agent-teams feature. Spawn rules will be enforced by a hook (PR 2): frontmatter `Agent(...)` limits do not apply to subagents (docs, 2026-11-21).

## Consequences
Nothing changes the gates: agents never approve or merge, `critical` speeds agents up but skips no gate, ask-first lanes stop for a human. Model and effort per role are tuned by cost, not fixed. Worktrees branch from the default branch, so the orchestrator must pass the working branch and integrate the worktree branches into it (it never merges a PR).

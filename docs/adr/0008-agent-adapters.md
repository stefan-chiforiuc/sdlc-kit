# 0008 Agent adapters and honest controls

Status: accepted (2026-11-19)

## Context
Agents differ in what can be enforced client-side. Overclaiming would give false safety; the real gates are server-side.

## Decision
- Core defines abstract agent controls (`core/policy/agent-controls.yml`). Every agent adapter must declare each as enforced | partial | advisory | unsupported.
- `enforced` (no known bypass class) and `partial` (common forms blocked, known bypasses) both need a `verified_by` test that names the control (harness-checked). Client-side hooks are `partial` at best; instructions are always advisory.
- Claude Code adapter: one hook script (`guard.sh`) for Bash and Edit|Write, hash-tracked in `.sdlc/agents/claude-code/`; settings, skills, agent and CLAUDE.md are project files created only if absent. This repo uses the same guard (harness asserts identical).
- Guard protects its own config (`.sdlc/`, `.claude/settings*.json`, `.claude/hooks/`, `.git/`): agents cannot weaken their guardrails; humans change them in reviewed PRs.
- `check` fails if the guard is not wired (both matchers, onFailure=block) or `disableAllHooks` is set in project/local settings, and checks an installed guard even if `.sdlc/config` omits the agent. User and managed settings are out of its sight; org enforcement uses managed settings.
- Copilot, Cursor, Codex: pointer files to AGENTS.md; no client-side controls claimed.

## Consequences
Agent-side safety stays convenience; rulesets, required reviews and CODEOWNERS remain the gate. Guard edits by an agent session need a human.

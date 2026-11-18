# 0001 Scope and direction

Status: accepted (2026-11-18)

## Context
We want a ready-to-use SDLC for existing repositories where agents and humans share one process.

## Decision
- Platform-neutral core (policy as code, pre-commit, plain files); adapters per platform later. GitHub adapter first because this repo lives there.
- Agent-agnostic via `AGENTS.md`; thin adapters for well-known agents (Claude Code first), extended later.
- Delivery: versioned templates + installer script, then an agent-driven generator that tailors config to the target repo.
- Stack-agnostic core; per-stack presets only where needed.
- Final approval is always human.

## Consequences
Some controls (e.g. required reviewers, environment approvals) cannot be neutral; they live in adapters and are documented as such.

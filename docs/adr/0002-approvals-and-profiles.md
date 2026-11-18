# 0002 Approvals and profiles

Status: accepted (2026-11-18)

## Context
Final approval must be human. Some projects have a single maintainer.

## Decision
- Profile `team` (default): 2 human approvals, none from the author or from an agent.
- Profile `solo`: 1 human approval, all other gates unchanged, plus a cooling-off delay before merge (default 24h) when the author is the same human. Agents still cannot approve.
- Profile `small` and the break-glass path are in ADR 0004.
- Profiles are config, not forks: one policy pack, different parameters.
- Audit trail: agent involvement is recorded with a commit trailer (e.g. `Co-Authored-By`) and an optional PR label. It is informational; it never changes gate rules.

## Consequences
`solo` is weaker by design and is shown in the Scorecard/report as such.

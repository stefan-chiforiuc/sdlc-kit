# 0006 GitHub adapter: humans apply, agents never admin

Status: accepted (2026-11-19)

## Context
Server-side rules are the real gate (docs/04-tooling.md). Creating rulesets needs Administration:write.

## Decision
- `apply.sh plan` is offline and prints the exact ruleset; a human admin reviews it, then runs `apply --yes` with their own token.
- Agent accounts get at most write (no admin/maintain); `check` verifies this and that no agent is a code owner.
- No bypass actors except an optional break-glass Team, mode `pull_request` (leaves a bypass audit entry; never `exempt`).
- `solo` profile maps to 0 approvals on GitHub (authors cannot self-approve); cooling-off stays policy-only.
- The agent guard hook blocking `apply` is a heuristic, not a gate; the control is that agents never hold an Administration:write token.
- Schema verified against the GitHub REST rules docs (2026-11-19). `role_name` values in `check` are UNVERIFIED.

## Consequences
GitHub evaluates required checks natively, not our rego. With no CI at all, a required check can never report; a human must adjust the ruleset (audited) or use the break-glass team. Full policy evaluation needs a CI job or app (later phase).

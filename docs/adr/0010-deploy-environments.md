# 0010 Deployment environments need a human reviewer

Status: accepted (2026-11-20)

## Context
The goal is a human as the final approval. Merges are covered by the ruleset (ADR 0006); production deploys were not.

## Decision
- GitHub environments carry the gate: required reviewers (humans, up to 6, one approval suffices), deployments only from protected branches (the default branch, which needs the human-reviewed merge), and a wait timer for `solo`.
- `apply.sh` refuses to render an environment without reviewers: an environment without a human reviewer is not an approval gate. Reviewers are numeric ids (`User:`/`Team:`), validated.
- Profiles map natively: `team`/`small` set `prevent_self_review: true`; `solo` allows self-review but its cooling-off delay becomes `wait_timer` (enforced by GitHub, unlike the merge delay).
- `check` requires the exact configured reviewer set, rejects any configured agent account as a reviewer (case-insensitive, any number of accounts), and fails unless environments are configured or `SDLC_NO_DEPLOY=1` is set explicitly (never vacuous).
- New abstract gate `deploy-human-approval`; every platform adapter must declare how it satisfies it.
- The agent guard blocks API writes to environments (partial, like rulesets).
- Schema verified against the GitHub REST environments docs (2026-11-20).

## Consequences
Jobs must name `environment:` to be gated; the kit does not write deploy workflows. Team membership, the admin-bypass setting and private-repo plan limits are not verified. A deploy-target adapter (cloud, k8s) would add OIDC and target-specific checks on top.

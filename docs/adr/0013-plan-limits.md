# 0013 Plan limits: say so, exit 3, change nothing

Status: accepted (2026-12-08)

## Context
This repository is private on a free GitHub plan. The API answers rulesets and branch protection with `403 Upgrade to GitHub Pro or make this repository public`. `curl -f` hid that message, and `check` then printed a misleading "ruleset missing".

## Decision
- `call` reports the HTTP status and the API's own message (truncated, never the token or the whole body). The plan-limit message maps to return code 3.
- `apply` and `check` probe the rulesets endpoint first and exit 3 before changing anything; environment plan limits are named as such. Exit codes: 0 ok, 1 drift or failure, 3 cannot be enforced here. A bad token (401), a network error, a redirect or any other probe failure is reported as itself (exit 1, nothing changed), never as a plan limit; the wording only counts on a 403. In `check` an environment plan limit is a named FAIL (exit 1); `apply` exits 3 for it.
- `plan` stays offline and carries a plan note.
- Verified in GitHub docs (2026-12-08): rulesets need a public repo or Pro/Team/Enterprise; environment required reviewers and wait timers need a public repo or Enterprise.

## Consequences
On a private free, Pro or Team repo the human-approval gates cannot be enforced server-side (reviewers on private repos need Enterprise); the kit says so instead of looking compliant. Options: public repo, a plan that supports it, or documented human discipline plus the local gates.

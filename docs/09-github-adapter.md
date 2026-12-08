# GitHub adapter (Phase 3)

`adapters/platform/github/` implements the core gates on GitHub (manifest lists which).

```
SDLC_REPO=owner/repo sh adapters/platform/github/apply.sh plan          # offline, review this
GITHUB_TOKEN=... sh adapters/platform/github/apply.sh apply --yes       # human admin only
GITHUB_TOKEN=... SDLC_AGENT_ACCOUNTS="bot" sh .../apply.sh check        # drift + agent-no-admin
sh .../audit-issue.sh <pr>   # stdin: data.sdlc.pr.audit lines -> audit issue (issues:write)
```

| Env | Meaning |
|---|---|
| `SDLC_PROFILE` | team (default from `profiles.yml`), small, solo |
| `SDLC_REQUIRED_CHECKS` | space list, default `harness` |
| `SDLC_BREAK_GLASS_TEAM_ID` | optional Team allowed to bypass via PR only |
| `SDLC_AGENT_ACCOUNTS` | agent logins to verify (not admin/maintain, not code owners, not environment reviewers); `check` fails if empty unless `SDLC_NO_AGENTS=1` |
| `SDLC_ENVIRONMENTS` | e.g. `production staging`: environments that gate deploys on a human reviewer; `check` fails if empty unless `SDLC_NO_DEPLOY=1` |
| `SDLC_ENV_REVIEWERS` | required with environments: numeric ids, `User:123 Team:456` (max 6; one approval is enough) |

Ruleset: no delete, no force push, linear history, PR required (profile approvals, code owners, last-push approval, stale dismissal, thread resolution), strict required checks.

Deploy approvals (ADR 0010): each environment gets the exact reviewers you list, `prevent_self_review` (false only for `solo`), `wait_timer` = the solo cooling-off delay (0 otherwise; `check` accepts that or longer; solo needs a numeric `cooling_off_hours`), and deployments only from protected branches. `check` fails on any difference, on an agent reviewer, or if deploys are not limited to protected branches. A job is only gated if it names the environment:
```yaml
  deploy:
    environment: production            # waits for a human reviewer
    permissions: { id-token: write }   # prefer OIDC to long-lived cloud secrets
```
Safety: env values are validated (no JSON/sed injection), `SDLC_API` must be https, the token is sent via a private header file (not argv), `check` fails when it cannot verify something (API error, hidden bypass list).
Limits: the kit does not write deploy workflows; agents' team membership is not checked; the admin-bypass setting is not verified; the agent guard hook is a heuristic (never give agents an admin token); sed/grep need GNU or Git Bash (macOS untested); agent-admin check uses unverified `role_name` values and misses custom roles/team grants; `check` is a drift check, not a full diff.

## Plan limits and exit codes (ADR 0013)
GitHub gates these features by plan and visibility (docs, verified 2026-12-08):

| Feature | Public repo | Private repo |
|---|---|---|
| Rulesets | all plans | Pro, Team, Enterprise |
| Environment required reviewers, wait timer | all plans | Enterprise only |

`apply` and `check` probe the live repo first. When GitHub answers `403 Upgrade to GitHub Pro or make this repository public`, they print the API message plus a hint and **exit 3** ("cannot be enforced here") without changing anything; 1 means drift or failure, 0 means all good. A bad token is reported as its own HTTP 401, not as a plan limit; the plan-limit wording only counts on a 403. Any other probe failure exits 1 without changes, and a redirect (3xx) is a failure. In `check`, an environment plan limit is a named FAIL line (exit 1); only `apply` exits 3 for it. `plan` is offline and only prints a plan note.

Order for a first application: (1) the required check (default `harness`) is green on the default branch, or merges are blocked; (2) `plan`, review; (3) `apply --yes` with an admin token you create and delete; (4) `check`.

Check before applying to a live repo:
- Linear history forces squash/rebase merges (this repo currently uses merge commits).
- `team` needs 3 people; a lone maintainer should use `solo` (0 approvals) or the break-glass team.
- No CI credits = required check never reports; see ADR 0006 consequences.
- Windows: run from Git Bash; PowerShell parity in Phase 5. Tests: `sh tests/github-adapter.sh` (offline, stub curl).

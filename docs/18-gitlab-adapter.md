# GitLab adapter (Phase 8)

`adapters/platform/gitlab/` sets the core gates on a gitlab.com project. **Not verified live**: written from GitLab's docs (read 2026-12-23) and tested offline with a stub `curl` only. Try it on a throwaway project first.

```
SDLC_REPO=group/project sh .sdlc/adapters/gitlab/apply.sh plan     # offline, review this
GITLAB_TOKEN=... sh .../apply.sh apply --yes                       # a human Maintainer or Owner only
GITLAB_TOKEN=... SDLC_AGENT_ACCOUNTS="bot" sh .../apply.sh check   # drift + agent roles
sh .../audit-issue.sh <mr>   # stdin: data.sdlc.pr.audit lines -> issue labelled break-glass
```

## What each plan enforces
| Gate | Free | Premium, Ultimate |
|---|---|---|
| no-bypass (nobody pushes directly) | yes | yes |
| protected-branch (Maintainers merge, no force push, fast-forward) | yes | yes |
| required-checks (pipeline must succeed) | yes | yes |
| agent-no-admin (agents below Maintainer; `check` only) | yes | yes |
| human-approval | **no** | yes |
| code-owner-review | **no** | yes |
| break-glass-recorded (audit events) | **no** | yes |
| deploy-human-approval | **no** | partly: a human must approve, but limiting deploys to protected branches is not possible |

On Free, a Maintainer can merge without any approval. `apply` still sets what Free offers, names the rest and exits 3.
The last gate is `unsupported` in the manifest: `check` fails until a human accepts it with `SDLC_ACK_UNSUPPORTED=deploy-human-approval`, and prints it every time.

Exit codes (ADR 0016): 0 all good; 1 drift, failure or something unreadable; 3 only the plan's limits remain.

## Settings
| Env | Meaning |
|---|---|
| `SDLC_PROFILE` | team (default from `profiles.yml`), small, solo |
| `SDLC_REQUIRED_CHECKS` | CI job names, default `harness` |
| `SDLC_APPROVERS` | Premium: the humans who may approve, numeric ids: `User:123 Group:456` |
| `SDLC_AGENT_ACCOUNTS` | agent usernames to check; or `SDLC_NO_AGENTS=1` |
| `SDLC_ENVIRONMENTS`, `SDLC_ENV_REVIEWERS` | Premium: environments and who must approve a deploy, same id format; **each** listed reviewer must approve; or `SDLC_NO_DEPLOY=1` |
| `SDLC_GITLAB_TIER` | `free`, `premium` or `ultimate`, if the token cannot see the plan |
| `SDLC_API` | https API address, for self-managed GitLab (out of scope, untested) |

## How it behaves
- `apply` reads everything first and changes nothing if it must refuse. If a later request fails, it says what is already in place.
- It never unprotects a branch. On Free, GitLab documents no API call to change who may push or merge in an existing rule, so `apply` stops and says what to click.
- GitLab applies the most permissive of all matching branch rules. `apply` refuses, and `check` fails, while a wildcard or inherited rule allows more.
- GitLab **approves a rule automatically** when it has fewer eligible approvers than required. `check` therefore wants one more than the profile's number (the author cannot approve): `team` needs 3.
- `apply` makes these exactly what you configured and **removes anything else**: push and merge levels of the branch rule, approvers of the `sdlc-human-approval` rule, deployers and approvers of the listed environments. Other approval rules stay. It keeps a merge freeze ("No one") and refuses to lower a higher approval count.
- The plan is read from the namespace, never guessed from an error. If it is not visible (perhaps always so in subgroups), set `SDLC_GITLAB_TIER`; a value GitLab contradicts is refused.
- The token goes through a private header file, never the command line.

## Limits
- GitLab requires a successful pipeline, not named jobs. `check` looks for the jobs in the latest default-branch pipeline; a merge request can still change `.gitlab-ci.yml`, so give that file a code owner.
- Committers cannot approve either. Several approvers committing to one merge request may leave too few, and the automatic approval above may then apply (unverified).
- Code owners who are not eligible approvers, members of owner groups and owners given by email are not checked.
- Maintainers and Owners can change these rules, and so can anyone a rule allows to unprotect the branch. `check` fails on the latter if GitLab shows it, else it prints that it is not verified. Same for an agent's custom role (Ultimate).
- `apply` does not repair who may unprotect the branch: if `check` fails on it, a Maintainer sets it to Maintainers in the project's branch rules.
- An agent written as `@bot1.` (trailing dot) in CODEOWNERS is not found. The installer's own `check` splits owners on spaces only, so it also misses `@g/humans,@bot1`; the adapter's `check` finds that one.
- To confirm on a live project: replacing push levels in one request, paging of protected environments, trial plan names, and that a quoted `/command` in an audit issue does nothing.
- Only Premium records rule changes. `check` proves that its token can read audit events, not that the record is complete.
- Group-level protected environments, security policies and external status checks are not read.
- **Agent guard gap:** the Claude guard blocks `apply.sh apply` typed plainly, but not `./apply.sh "apply" --yes` (GitHub's too), direct `curl` or `glab api` writes to GitLab, or `glab mr merge` and `glab mr approve`. Closing it means changing `guard.sh`, a human decision. Until then, never give an agent a Maintainer token.

## CODEOWNERS on GitLab
Read from `CODEOWNERS`, `docs/`, then `.gitlab/`; never `.github/`. The installer and inspector count only rules before the first `[section]`, treat any `!` exclusion or malformed heading there as not covered, and need the trailing slash in `/.sdlc/` (`/.sdlc/**` reaches one level only).

Tests: `sh tests/gitlab-adapter.sh`.

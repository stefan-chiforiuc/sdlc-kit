# Kit review (2026-12-22/23)

Status: findings and recommendations by an agent; nothing here is decided or fixed. Goal used as the yardstick: agents and humans deliver side by side on the same road, protected by real hardening.

**Verdict:** the core idea is right (one road, same gates for everyone, a human decides), but the kit is too big and its weight is in the wrong place. Cut roughly 60% of the code, add the few missing parts, then try it on one real project.

## Where the weight is
Shares of about 4,070 lines (code, templates and most tests; docs excluded).

| Part | Share | Helps the goal? |
|---|---|---|
| Installers (sh, ps1) | 30% | only delivers the kit; about 60 files in a default Claude install (counted from the source) |
| GitHub rules, policy, gates, hooks | 22% | yes, this is the product |
| Claude guard and hooks | 20% | a little; bypassable (ADR 0012) |
| Release signing and audit | 13% | not yet |
| Agent team | 12% | a different product: how agents work, not whether the result is safe |

## Gaps in what exists
How each was checked is in brackets.
1. No separate agent identity: agents act as the maintainer's account. All 21 PRs were opened and merged by it with no reviews; 19 had a failing check on the head commit, at least the first for CI billing. [GitHub API]
2. `main` has no ruleset, protection or CODEOWNERS; secret scanning and push protection are off. [GitHub API, 2026-12-22]
3. `pr.rego` is never evaluated outside tests. [searched]
4. `pr.rego` allows when unsure: empty input, unknown profile, no checks reported, missing `sensitive_paths` or `hours_since_last_push`, agent login in another letter case. [ran]
5. An agent's operator counts as an independent approver (`small`: one person plus a bot passes). [ran]
6. The ruleset names required checks without a source (`integration_id`), so anyone with write access can set them. [template, GitHub docs]
7. `strict-gates` is not a required check by default, although ADR 0014 says scanner findings block merges. [read]
8. The installer adds no CI workflow, but the ruleset requires `harness`; PRs in a new project would wait forever. [read, not run]
9. The CI-outage path cannot pass: gates record a short commit id, the policy compares it with the full head SHA. [ran]
10. The guard misses GitHub's refs, contents and merges APIs and all MCP tools, and allows edits to `core/policy/`, `core/gates/` and `tests/`. [sample hook input]
11. Agent plans live in the git-ignored `.agent-work/`: humans cannot see them and cloud sessions lose them. [read]

## Problems the kit barely touches
1. Correctness: no gate runs the project's own build, tests or lint.
2. Weakened or skipped tests: forbidden in AGENTS.md, detected nowhere.
3. Reviewer overload: the same approvals for every change invite rubber-stamping; scrutiny should follow risk.
4. Intent: nothing links a PR to acceptance criteria.
5. Accountability: no named human owner for an agent's PR.
6. After the merge: no rollback step or production feedback.

## Proposed small kit (about 10 files)
| Step | Same for humans and agents | Enforced by |
|---|---|---|
| Intent | issue with acceptance criteria and a human owner | PR check |
| Build | branch; agents use their own identity and a sandbox (docs/19) | platform permissions, sandbox |
| Prove | build, tests, lint, secrets, dependencies | required CI checks |
| Flag risk | removed or skipped tests, new dependencies, sensitive paths, very large changes | CI check asking for more review |
| Decide | one human approval, two when flagged | ruleset plus the risk check |
| Ship | human approves production; the PR says how to roll back | environment |

An **attack test** is the main feature: with the agent's credentials, try to push to `main`, forge a check, self-approve, merge and edit a workflow. Every attempt must fail on the server.

Ruleset in two parts: *integrity* (PR, pinned checks, no force push; nobody bypasses) and *human approval* (approval, code owners; named humans may bypass through a PR, recorded). This replaces the `solo` profile's zero approvals. Not tried live.

## What to do with each part
- **Keep:** GitHub adapter, secret and dependency gates, CODEOWNERS and templates, a shorter AGENTS.md, one independent reviewer agent.
- **Shrink:** guard to a few rules, policy to the risk check, installer to one copy step.
- **Move to an optional repo:** the agent team.
- **Remove:** CI-outage path, custom release signing, PowerShell installer, generator plan (Phase 6), unused platform plans.
- **Add:** project tests in CI, risk check, sandbox, attack test.

## Decisions needed from the maintainer
1. Who is it for? Assumed: small teams. A company that blocks Node/Python or releases offline justifies the PowerShell installer and the signing.
2. Main platform: GitHub, or Bitbucket + Trello (docs/17)?
3. Is the agent team a goal in itself? If so, as a second product.

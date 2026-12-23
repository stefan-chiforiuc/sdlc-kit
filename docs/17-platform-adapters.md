# Platform adapters (Phase 8): design

Status: contract and installer detection built (ADR 0016); no adapter built yet. Targets: GitLab, Azure DevOps Services, Bitbucket Cloud.

## Shape
Each adapter mirrors the GitHub one: `manifest.yml`, offline `plan`, `apply --yes` by a human with their own token, drift `check`, exit 3 where the plan tier cannot enforce (ADR 0013), offline tests with a stub `curl`. Like GitHub, adapters configure rules and write no pipelines.

## What each platform offers (official docs read 2026-12-23)
| Gate | GitLab | Azure DevOps | Bitbucket Cloud |
|---|---|---|---|
| protected-branch | protected branches, fast-forward; Free | branch policies force PRs; force push is a permission; merge types | branch restrictions `push`, `force`, `delete` |
| human-approval | required approvals, author and committer excluded; Premium | minimum reviewers, creator not counted, reset on push, last pusher | approvals check, author not counted; enforced only on Premium |
| code-owner-review | Code Owners; Premium | no CODEOWNERS read; required reviewers by path | `.bitbucket/CODEOWNERS` adds reviewers; no enforcing check found |
| required-checks | not read yet | build validation policy | passing-builds check; enforced only on Premium |
| no-bypass | roles; not fully read | two "Bypass policies" permissions | merge checks; not fully read |
| deploy-human-approval | deployment approvals; Premium | environment approval and branch control checks | deployment permissions, Premium |

So GitLab Free and Bitbucket Free or Standard cannot enforce human approval. Plan limits for Azure DevOps were not checked.

## Not yet verified (verify before building each adapter)
- REST endpoints and payloads, except the Bitbucket branch-restriction kinds.
- Member or permission APIs for `agent-no-admin`, and audit events for `break-glass-recorded`, on all three.
- GitLab pipeline requirement and CODEOWNERS lookup order. Azure DevOps reviewer policy API.
- Nothing runs live without a test project and a token per platform; until then each adapter is marked unverified.

## Kit changes outside the adapters
- Installer (sh and ps1), done: detects `gitlab.com`, `dev.azure.com`, `visualstudio.com`, `bitbucket.org` by the remote's host (also ssh aliases such as `gitlab.com-work`), never by its path; an unknown host keeps the installed platform or is named in a note. Until an adapter exists it says so and installs `none`; `--platform` refuses it.
- CODEOWNERS: `check` and the inspector assume GitHub's locations and syntax; they become platform-aware.
- Guard: it blocks agent writes to GitHub rulesets only. The new APIs need the same rule, a change to `guard.sh` that needs a human go-ahead.
- Harness adapter contract, done: `tests/contract.sh`, ADR 0016.

## Order (one PR each)
1. Contract change and installer detection.
2. GitLab: closest to the GitHub model.
3. Azure DevOps.
4. Bitbucket: the most gaps.

## Open questions
- Plan tiers, answered 2026-12-23: use whatever each plan offers and name what it cannot enforce (ADR 0016).
- Can you provide a throwaway project and token on any of the three for a live test?
- Self-managed GitLab, Azure DevOps Server or Bitbucket Data Center: out of scope unless you need them.

## Sources
docs.gitlab.com (protected branches, approval settings, approvals, code owners, deployment approvals, merge methods); learn.microsoft.com (branch policies, repository permissions, approvals and checks); support.atlassian.com (branch permissions, merge checks, code owners, deployments); developer.atlassian.com (branch restrictions API).

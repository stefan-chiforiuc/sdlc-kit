# Bitbucket + Trello agent flow (saved design)

Status: design and draft files only, not wired into the installer or any adapter. Decision draft: [ADR 0016](adr/0016-bitbucket-trello-flow.md). Draft files: [drafts/bitbucket-trello](../drafts/bitbucket-trello). Facts checked in vendor docs on 2026-12-23; re-check with `verify-tool` before building.

## Flow
1. A human moves a Trello card to **Ready for agent**; a Trello automation rule starts the Bitbucket custom pipeline `agent-task`.
2. **Take card**: moves the card to In progress, saves the task text.
3. **Implement**: Claude Code runs as a Bitbucket Agentic Pipelines step in a fresh container and leaves a patch.
4. **Publish**: applies the patch on `agent/<card id>`, opens one PR per card, moves the card to Review. Unclear cards go to Needs info with Claude's questions.
5. A human reviews and merges.

| Step | Environment | Variables | Bitbucket token scope |
|---|---|---|---|
| Take card | `trello-take` | `TRELLO_KEY`, `TRELLO_TOKEN`, `LIST_READY`, `LIST_DOING` | read git |
| Implement | `agent-run` | `ANTHROPIC_API_KEY` (own key, spending limit) | read git |
| Publish | `trello-publish` | `TRELLO_KEY`, `TRELLO_TOKEN`, `LIST_REVIEW`, `LIST_NEEDS_INFO` | write git, write pullrequest |

The agent step never holds the Trello or write credentials. The publish step never runs the agent's code and refuses patches to the pipeline, `.agent-ci/`, `.claude/`, CLAUDE.md, AGENTS.md or CODEOWNERS.

## Setup (human)
- Bitbucket Standard or Premium, Agentic Pipelines enabled in the workspace. Secrets go in the environments above, never in repository variables.
- `main`: write and merge access for named humans only, "Pipelines write access" empty, one approval, one successful build.
- Trello rule: card added to Ready -> POST to `https://api.bitbucket.org/2.0/repositories/WORKSPACE/REPO/pipelines/` with a repository access token (`pipeline:write` only) and this payload:
```json
{"target": {"type": "pipeline_ref_target", "ref_type": "branch", "ref_name": "main",
  "selector": {"type": "custom", "pattern": "agent-task"}}}
```

## Optional front end: a Claude Code project
A project with the Trello connector and no repository can prepare cards (goal, acceptance checklist) and move them to Ready when the human says so. It cannot do the coding: Claude cloud sessions clone and open PRs on GitHub only. Connectors act as the user, so keep approval prompts on for card changes and never schedule the move to Ready. The Atlassian connector is not needed; if added, read tools only.

## Limits
- Without Bitbucket Premium, merge checks only warn, and environments cannot be limited to `main`: anyone with write access can read their secrets by editing the pipeline on a branch.
- The container has open internet access; sensitive code needs a self-hosted runner behind a firewall.
- Anyone who can move cards can start the agent; the token stored in Trello can start any pipeline in the repo.
- A failed run leaves its card in In progress (the build link is in the comments).

## Verified and not verified
- Verified offline: `sh drafts/bitbucket-trello/test.sh` (12 checks, fake Trello and Bitbucket APIs).
- NOT verified: any run on real Bitbucket, Trello or Agentic Pipelines; that a PR opened by a pipeline starts its own build; that a card moved through the Trello connector fires the rule; which Trello plan includes HTTP requests.

## Tasks for the feature PR
1. Accept ADR 0016. Decide: is Bitbucket + Trello the main target or a second one next to GitHub?
2. Run the draft on a throwaway Bitbucket repo and board; fix what the live run shows.
3. Attack test with the agent's credentials: push to `main`, merge, edit the pipeline, read Trello secrets. All must fail.
4. Make it stack-neutral: the draft assumes Node (`npm ci`, lint, test).
5. Move it to `adapters/platform/bitbucket/` with a manifest that satisfies every gate in `core/policy/gates.yml`; wire the tests into `tests/run-all.sh` and the installer.

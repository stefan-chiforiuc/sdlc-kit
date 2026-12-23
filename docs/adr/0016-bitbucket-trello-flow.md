# 0016 Bitbucket + Trello agent flow

Status: proposed (2026-12-23); draft files only

## Context
A task on a Trello board that is ready to implement should be done by an agent in a sandbox and end in a Bitbucket PR. The kit supports only GitHub today.

## Decision
- The sandbox is a Bitbucket Agentic Pipelines step running Claude Code, one fresh container per card.
- Three steps with separate credentials: take the card, implement, publish. The agent step gets no Trello or write credentials and hands over a patch; the publish step never runs the agent's code.
- A human starts the work (moves the card) and a human merges. One branch and PR per card.
- A Claude Code project may prepare cards through the Trello connector; it is optional and never the sandbox.

## Consequences
Real merge enforcement needs Bitbucket Premium. Nothing has run on the live services yet. Details, limits and the task list are in docs/17.

@AGENTS.md

## Claude Code specifics
- Use the skills in `.claude/skills/` (`phase-close`, `new-adr`, `verify-tool`).
- Have `gate-reviewer` (agent) review any change to `core/policy/` before commit; you must not self-approve policy changes.
- Scratch files go in the session scratchpad, never in the repo.
- Front desk (when `.claude/agents/orchestrator.md` exists): answer questions and trivial one-step edits yourself; hand any other work to the `orchestrator` agent and relay its short result (docs/13).

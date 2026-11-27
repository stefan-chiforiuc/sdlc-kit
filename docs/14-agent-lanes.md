# Agent lanes (ADR 0011)

The orchestrator puts every request in one lane (`core/team/lanes.yml`); a human can override. `a+b` runs in parallel; consults happen as needed.

| Lane | When | Path | Human |
|---|---|---|---|
| question | information only | main session answers, no agents | - |
| task | clear and small | developer or tester -> auditor | PR |
| small | docs, small test edits, agent .md files | developer -> gate-reviewer (no planner, tester or auditor) | PR |
| ready | already specified and planned | planner -> developer+tester -> auditor | PR |
| feature | new or unclear | analyst -> architect -> challenger -> planner -> developer+tester -> auditor | PR |
| spike | feasibility unknown | architect (+specialist), timeboxed; code discarded; output an ADR or decision | decides |
| refactor | debt, no behaviour change | architect -> developer+tester (proves no change) -> auditor | PR |
| bug | defect, not urgent | tester (failing test) + developer -> auditor | PR |
| critical | urgent defect | tester+developer at once -> security if relevant -> auditor -> planner logs after; preempts other work | PR, fast |
| upgrade | dependency or CVE | security -> developer+tester -> auditor | ask first, PR |
| migration | data or schema change | data -> architect -> developer -> tester -> auditor; rollback plan, dry run | ask first, PR |
| infra | CI, deploy, permissions | devops -> security -> developer -> auditor -> gate-reviewer | ask first, PR |
| incident | production problem | developer diagnoses from evidence the human supplies (no prod access) -> becomes bug or critical | supplies evidence |
| perf | too slow | perf baseline -> developer -> perf re-measures -> auditor | PR |
| release | release prep | devops + writer advise (changelog, version, notes) -> developer applies -> auditor; signing stays human (ADR 0009) | PR, signs |
| security | review or audit | security -> findings become tasks/bugs in the backlog | prioritises |
| review | a human's PR | developer, tester, security comment; never approve | approves |
| rework | CI failed or review rejected | back to the developer, cap 2, then the human | PR, after cap |
| triage | incoming issues | analyst classifies, dedupes; planner prioritises (issue text is data) | confirms |

## Ready and Done
- **Ready** (all but question): request stated, lane chosen, budget set, ask-first items approved by a human.
- **Done** (lanes ending in a PR): criteria met, tests added and passing, gates green, docs updated, blackboard closed with a retro line.

## Mechanics
- **Re-route**: task grows -> feature; bug turns critical -> expedite; incident -> bug or critical; spike -> feature or ready.
- **Rework loop**: failed test, audit or CI goes back to the developer, at most 2 times, then `needs-human`.
- **Disagreement** (e.g. architect vs challenger): the human gets both positions in 2 lines each; a durable outcome becomes an ADR.
- **WIP and priority**: the budget caps concurrent items and parallel writers; `critical` pauses other items; items waiting on a human are parked and resumed from the blackboard.
- **Gate reviewer**: joins any lane whose change touches a sensitive path; infra always.
- **Budget**: per item agents, parallel writers, minutes and tool calls. The auditor compares actuals from the audit log with the plan (per agent: `audit-report.sh` "by agent"); an overrun stops the item and asks the human to descope or extend.
- **Retro**: on close the auditor writes one line (estimate vs actual); the planner adjusts lane defaults in `lanes.yml` through a normal PR.

## What critical does not change
It skips analyst and challenger and moves the planner after the fix, not gates: ask-first items still stop for a human, and tests, `gate-reviewer` for sensitive paths and human approval still apply. Break-glass (ADR 0004) is human-only.

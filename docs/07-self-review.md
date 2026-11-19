# Self-review (end of phase 1)

Findings from auditing our own work, and what was done or is planned.

| # | Finding | Status |
|---|---|---|
| 1 | Repo did not follow its own rules (no hooks, CI, AGENTS.md) | Fixed: hooks on, `AGENTS.md`, `CLAUDE.md`, CI harness |
| 2 | OPA fetched ad hoc, unpinned | Fixed: `tools/get-opa.sh`, version + SHA-256 pinned |
| 3 | Agent could push to main / skip hooks / merge | Fixed: `.claude/settings.json` deny rules + `guard.sh` hook, tested in harness |
| 4 | No independent review of agent's own work | Added `gate-reviewer` agent (read-only); human still approves |
| 5 | Repeated chores done by hand | Added skills: `phase-close`, `new-adr`, `verify-tool` |
| 6 | Tool research rests on vendor blogs | Claude Code claims verified (docs/04-tooling.md); other tools still open |
| 7 | Harness and hooks are `sh` only; Windows untested | Open: PowerShell parity + Windows CI job (Phase 5) |
| 8 | Break-glass follow-up/audit not enforced by policy | Open: add audit-issue + overdue checks (Phase 3) |
| 9 | Break-glass leaves sensitive-path rule active (undecided) | Open: decide in an ADR |
| 10 | Repo itself has no branch protection | Open: apply via GitHub adapter (Phase 3); needs a human admin |
| 11 | Secret scan fallback is pattern-only | Accepted: gitleaks is the real control (Phase 2) |

Guard hook is best-effort text matching; real enforcement is server-side rules (Phase 3).
| 12 | Hook crash would not block | Fixed: `onFailure: block` set |
| 13 | CI failed in 2s: no Actions credits (billing), not a code fault. PR #1 merged by the human with the check red | Lesson: a hosted CI gate can be unavailable; keep a local fallback (see below) |

## Lesson: CI availability
A required gate that cannot run is either a blocker or a bypass. Decide per project:
- Local fallback: a `pre-push` hook running `tests/run-all.sh` (proposed, Phase 2).
- Self-hosted or alternative runner documented in the platform adapter.
- A red or missing required check merged by a human should be recorded like break-glass (ADR 0004).

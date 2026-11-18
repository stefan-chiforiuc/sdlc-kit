# 0004 Break-glass and small-team profile

Status: accepted (2026-11-18)

## Context
Holidays or small teams may leave too few approvers while a critical fix is needed. The bypass must exist, be human-only and be recorded.

## Decision
- Add profile `small`: 1 approval from a human who is not the author (2 devs). Profiles: `team` (2), `small` (1), `solo` (1 + delay). Delay is configurable, default 24h.
- Break-glass lowers only the approval count (and waives the solo delay). Security and CI gates (secrets, tests, SAST) still run; they are not bypassable.
- Only named humans (`break_glass_users` in config) may invoke it. Agents and their tokens can never be on that list.
- Invocation needs a written reason and creates an audit issue automatically (who, what PR, why, time).
- Follow-up: a normal review of the merged change is due within a set window (default 3 working days); the report lists open and overdue items.
- Usage is counted in the periodic report; frequent use is a signal to fix staffing or process.

## Consequences
The mechanism depends on platform features (ruleset bypass list, audit log), so each platform adapter must declare how it satisfies `break-glass-recorded`.

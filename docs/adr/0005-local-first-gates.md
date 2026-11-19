# 0005 Local-first gates and CI outage

Status: accepted (2026-11-18)

## Context
Hosted CI can be unavailable (PR #1 merged with a red check: no Actions credits).

## Decision
- Gates are native sh scripts (`core/gates/`) runnable locally; CI only calls them.
- Each gate has a baseline (no extra tools) and an enhanced scanner. Missing scanner = WARN; `SDLC_STRICT=1` makes it FAIL.
- `pre-push` hook runs the gates, so pushes are checked without CI.
- Check status `unavailable` is not `failed`: allowed only with a strict, PASS local gate attestation bound to the head SHA (break-glass does not waive it), human approvals still required, and always listed in `data.sdlc.pr.audit` for an audit issue + follow-up review.
- `failed` checks stay non-bypassable.

## Consequences
The attestation (`.sdlc/out/attestation`) is self-reported evidence, not proof (strict means all scanners ran); the human reviewer and a later CI rerun are the backstop.

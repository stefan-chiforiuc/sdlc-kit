# 0016 Platform adapters may declare a gate unsupported

Status: proposed (2026-12-23)

## Context
The harness requires every platform manifest to list all eight gates under `satisfies`. Some platforms cannot enforce some gates, or only on a paid plan (docs/17). Listing them as satisfied would be false.

## Decision
- A manifest lists every gate exactly once: under `satisfies` or under a new `unsupported` list with a reason.
- A gate that needs a paid plan stays under `satisfies`, names the plan, and `apply`/`check` exit 3 without it (ADR 0013).
- `check` fails while any gate is `unsupported`, unless the human sets an explicit acknowledgement variable naming that gate; the line is still printed.
- The GitHub manifest is unchanged.

## Consequences
The harness adapter contract changes (`tests/`, sensitive path). Teams on such a platform see the gap instead of a green check, and rely on human discipline for that gate.

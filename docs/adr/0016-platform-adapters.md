# 0016 Platform adapters may declare a gate unsupported

Status: accepted (2026-12-23)

## Context
The harness requires every platform manifest to list all eight gates under `satisfies`. Some platforms cannot enforce some gates, or only on a paid plan (docs/17). Listing them as satisfied would be false.

## Decision
- A manifest lists every gate exactly once: under `satisfies`, or under `unsupported` as `- <gate>: <reason>`. `tests/contract.sh` rejects missing, duplicate, unknown and reasonless gates, and proves it on fixtures.
- A gate that needs a paid plan stays under `satisfies` and names the plan. On a lower plan `apply` configures what that plan offers, names each gate it cannot enforce and exits 3; `check` exits 3 for those gates alone, 1 on any drift or failure. If the plan cannot be determined, both exit 1.
- `check` fails while any gate is `unsupported`, unless the human names it in `SDLC_ACK_UNSUPPORTED` (space separated gate ids); the line is printed either way.
- The GitHub manifest and its exit codes (ADR 0013) are unchanged.

## Consequences
Teams on such a platform see the gap instead of a green check, and rely on human discipline for that gate. An adapter with an unsupported gate must implement the acknowledgement; the contract test checks that `apply.sh` mentions it, the adapter's own tests check that it works.

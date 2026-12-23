# 0012 Guard freeze: a speed bump, not a boundary

Status: accepted (2026-11-27)

## Context
`guard.sh` parses shell text with regexes. Every round of bypass-hunting found another gap (quote splitting, encoded pwsh, interpreters, aliases) and each fix added false positives. Text parsing cannot become a boundary.

## Decision
- Keep every current guard rule. No more bypass-hunting or new rules on the regex guard.
- The guard stays a speed bump that catches honest mistakes. Server-side rules (docs/09) remain the gate that counts.
- Real isolation is the long-term boundary: a devcontainer, or the Claude Code sandbox via WSL2. Deferred; tracked in docs/03-plan.md.
- Only narrow false-positive fixes that open no bypass are allowed. Otherwise a false positive is documented (docs/11).
- Amended 2026-12-23 by the maintainer: when a platform adapter is added, the guard gets the same merge, approve and admin rules for it that GitHub has (GitLab done, plus a quoted `"apply"`). Still no bypass-hunting.

## Consequences
Known gaps and false positives stay listed in docs/11 and the plan, not fixed. Anything that must hold against a hostile or careless agent needs the sandbox, not another regex.

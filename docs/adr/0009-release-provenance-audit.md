# 0009 Release provenance and audit, native and human-signed

Status: accepted (2026-11-19)

## Context
Hosted CI may be unavailable (ADR 0005) and companies may block extra runtimes (ADR 0003). Releases need integrity and a human accountable for them.

## Decision
- Sign with OpenSSH (`ssh-keygen -Y`): signed git tag + signed `SHA256SUMS`. Verification pins the real `ssh-keygen`, never a user-configured signing program.
- Releases are human-only by key custody: the releaser must be in `allowed_signers`; neither the releaser nor the tag signer may be a configured agent account (by identity string); verify rejects agent signers too and requires `releasedBy` to equal the signer. `allowed_signers` lives in protected `.sdlc/` (code-owner reviewed).
- A release needs a signed tag on HEAD, a commit reachable from the local `origin/<default>` (fetch first; this is not proof of review), strict gates, and a new output dir. Unscanned and no-remote-check releases are possible but explicit, recorded in provenance, and rejected by verify unless allowed.
- The embedded tar commit id is a consistency check only; content is proven by rebuilding from the tag.
- Provenance is an in-toto-shaped statement with a custom predicate, honestly labelled self-attested. No SLSA level is claimed.
- Without syft the SBOM is a labelled baseline inventory, not a dependency SBOM.
- Agent audit: optional hook logs tool-call attempts (redacted, local, 0600); `audit-report.sh` adds trailer-based history stats. Both are evidence, not proof.
- Deferred: Sigstore/SLSA L3 (CI), Scorecard (schema unverified, needs network), central log shipping.

## Consequences
Anyone with git and OpenSSH can cut and verify a release offline. Trust rests on who holds keys and who reviews `allowed_signers`.

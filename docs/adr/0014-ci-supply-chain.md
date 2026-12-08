# 0014 CI supply chain: pin everything, strict scanners, provenance

Status: accepted (2026-12-08)

## Context
The repository is public, so GitHub Actions and code scanning are free. CI ran only the harness; scanners ran in baseline mode (WARN when missing) and no workflow produced provenance.

## Decision
- Pin policy: every action by full commit SHA with a `# vX.Y.Z` comment; every downloaded scanner by version and SHA-256 (`tools/get-scanners.sh`, like `get-opa.sh`). semgrep is installed from PyPI by version only (no hash lock yet); its `p/default` rules load at run time.
- Update cadence: by hand, through a PR, after `verify-tool`. No auto-update bot yet.
- `harness.yml` gains a `strict-gates` job: `SDLC_STRICT=1`, so a missing scanner fails; SBOM and attestation are uploaded as an artifact.
- `scorecard.yml` (OpenSSF Scorecard, weekly and on `main`) and `release-attest.yml` (build provenance for a `v*` tag archive, no GitHub Release) hold least-privilege job permissions.
- The harness fails on a workflow without top-level `permissions`, an action not pinned by SHA, `pull_request_target`, or a scanner without a pinned version/hash.

## Consequences
Scanner findings now block merges via the `harness` check. The scorecard and attestation workflows cannot run on a PR: they are UNVERIFIED until the first run on `main` and the first tag. GitHub attestations complement, not replace, the OpenSSH-signed release (ADR 0009).

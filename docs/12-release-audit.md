# Release and audit (Phase 7)

Native tools only: `git`, `ssh-keygen` (OpenSSH; built into Linux, macOS and Windows 10+), `sh`. Installed to `.sdlc/release/`.

## Cut a release (a human, locally)
```
git tag -s v1.2.3 -m v1.2.3            # needs: git config gpg.format ssh; user.signingkey <your key>
sh .sdlc/release/release.sh --tag v1.2.3 --key ~/.ssh/id_ed25519 --identity you@example.com
```
Output in `.sdlc/out/release/v1.2.3/` (built in `.partial`, renamed when complete): `name-1.2.3.tar.gz` (deterministic on the same git/gzip toolchain; submodules not included), `sbom.cdx.json` (syft, scanning the archived content) or a labelled baseline `inventory.txt`, `provenance.json`, `SHA256SUMS`, `SHA256SUMS.sig`.

It refuses unless: the tree is clean; the tag is annotated, signed by someone in `.sdlc/release/allowed_signers`, and on HEAD; the commit is reachable from your LOCAL `origin/<default>` (run `git fetch` first; a direct push to the default branch also passes); strict gates pass (missing scanners fail); neither you nor the tag signer is a configured agent account; the output dir is new.
Escape hatches are explicit and recorded: `--accept-unscanned`, `--no-remote-check`.

## Verify (anyone)
```
sh .sdlc/release/verify.sh BUNDLE --signers TRUSTED_allowed_signers --tag v1.2.3
```
Checks: signature by an allowed signer who is not an agent account, every hash, artifact == provenance subject, SBOM listed, the commit id embedded in the tarball matches the provenance commit (a header consistency check, not a content proof: rebuild from the tag to prove content), strict gates, default-branch check. Files in the bundle that SHA256SUMS does not list are ignored. Use a signers file you trust, never one from the bundle. Unscanned or unchecked releases fail unless you pass `--allow-unscanned` / `--allow-no-remote-check`.

**What this is:** a self-attested, signed provenance statement (in-toto shaped, custom predicate `urn:sdlc-kit:release:v1`). **What it is not:** a SLSA-verified build; the builder is the releasing human's machine.
**Key custody is the human-only control.** Never give an agent a signing key; `allowed_signers` is a trust anchor (code-owner reviewed).

## Audit
- `sh .sdlc/release/audit-report.sh [--range A..B] [--since YYYY-MM-DD]`: agent-assisted commits (Co-Authored-By trailers; `SDLC_AGENT_TRAILERS` regex) and a summary of the local agent log.
- Optional Claude Code hook `audit.sh` (settings template wires it): one JSON line per tool-call attempt (with the subagent name as `agent`; the report counts calls per agent) in `.sdlc/out/agent-audit.jsonl` (git-ignored, 0600), common secret patterns redacted (assignments with token/secret/pass/key/auth names, URL credentials, `-u user:pass`, Bearer/Basic, AWS/GitHub/Slack keys, 32+ char strings; not exhaustive), ASCII-only, truncated. Records attempts, not whether the guard blocked them.
- Limits: trailers are self-reported; the log is a local file (ship it to a central store for real audit); no tamper-proofing.

## CI provenance and Scorecard (ADR 0014)
- `release-attest.yml`: on a `v*` tag, builds the archive and attaches a GitHub build-provenance attestation (`gh attestation verify`). Complements the signed release; creates no GitHub Release. It attests only that the archive was built from that tag's commit by this workflow; protect `v*` tags with a ruleset. UNVERIFIED until the first tag.
- `scorecard.yml`: OpenSSF Scorecard, weekly and on `main`, SARIF to code scanning. UNVERIFIED until the first run on `main`.

## Deferred
SLSA L3 builds, log shipping, Windows run of these scripts (Git Bash assumed; untested).

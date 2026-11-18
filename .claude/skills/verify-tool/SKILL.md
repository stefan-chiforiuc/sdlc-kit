---
name: verify-tool
description: Verify a third-party tool or claim before adopting it - official docs, version, license, pinned checksum. Use before adding any tool to docs/04-tooling.md or CI.
---
1. Find the official docs/repo (not blogs). Note version, license, maintainer, last release.
2. Confirm the specific claim (flag, behavior, platform support) in the docs or by running it.
3. For downloads: pin version + SHA-256 from the publisher; never run unverified binaries.
4. Record in `docs/04-tooling.md`: source link, version, status (verified / unverified). Unverified stays labelled.

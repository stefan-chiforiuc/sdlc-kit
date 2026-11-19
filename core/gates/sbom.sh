#!/bin/sh
# Gate: SBOM. Needs syft; writes .sdlc/sbom.cdx.json (CycloneDX).
command -v syft >/dev/null 2>&1 || { echo "syft missing"; exit 3; }
mkdir -p .sdlc && syft dir:. -q -o cyclonedx-json=.sdlc/sbom.cdx.json && echo "sbom written" || { echo "syft failed"; exit 1; }

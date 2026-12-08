#!/bin/sh
# Install the scanners that strict gates need (Linux amd64): gitleaks, osv-scanner, syft, semgrep.
# Usage: sh tools/get-scanners.sh DEST   -> prints DEST/bin (add it to PATH)
# Binaries: every download is checked against a SHA-256 pinned HERE; the value comes from the publisher's own checksum file for exactly that
# release (verified when pinned). A mismatch aborts before anything is unpacked. Bump versions and hashes together, by a human-reviewed PR (docs/04-tooling.md).
# semgrep is a Python package: pinned by version only (not hash-locked, a documented follow-up) and installed into its own venv.
set -e
GITLEAKS_VER=8.30.1; GITLEAKS_SHA=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
OSV_VER=2.7.1;       OSV_SHA=fb7dab19a8bd9bbe5c3189f09d4b7ee1820c9553a23bac202648a56efd2f6ee8
SYFT_VER=1.57.2;     SYFT_SHA=ad92bd3ec1b94a3df01d4d0aec199afa9c42b72e86da436ff5f837914d32706b
SEMGREP_VER=1.188.0
dest=${1:?usage: sh tools/get-scanners.sh DEST}
mkdir -p "$dest/bin" "$dest/dl"
fetch() { # URL SHA256 OUTFILE
  curl -fsSL -o "$3" "$1" || { echo "get-scanners: download failed: $1" >&2; exit 1; }
  echo "$2  $3" | sha256sum -c - >&2 || { echo "get-scanners: checksum mismatch for $1" >&2; exit 1; }
}
fetch "https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_VER/gitleaks_${GITLEAKS_VER}_linux_x64.tar.gz" "$GITLEAKS_SHA" "$dest/dl/gitleaks.tgz"
tar -xzf "$dest/dl/gitleaks.tgz" -C "$dest/bin" gitleaks
fetch "https://github.com/google/osv-scanner/releases/download/v$OSV_VER/osv-scanner_linux_amd64" "$OSV_SHA" "$dest/bin/osv-scanner"
chmod +x "$dest/bin/osv-scanner"
fetch "https://github.com/anchore/syft/releases/download/v$SYFT_VER/syft_${SYFT_VER}_linux_amd64.tar.gz" "$SYFT_SHA" "$dest/dl/syft.tgz"
tar -xzf "$dest/dl/syft.tgz" -C "$dest/bin" syft
python3 -m venv "$dest/semgrep-venv" >&2
"$dest/semgrep-venv/bin/pip" install -q "semgrep==$SEMGREP_VER" >&2
ln -sf "$dest/semgrep-venv/bin/semgrep" "$dest/bin/semgrep"
echo "$dest/bin"

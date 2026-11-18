#!/bin/sh
# Download OPA (pinned) and verify SHA-256 before use. Usage: sh tools/get-opa.sh [dest]
# Prints the binary path. Linux amd64 only for now (Windows: tools/get-opa.ps1 planned).
set -e
VER=1.22.4
SHA=35e3b352e715e80624ead6c89930d8585f6f7d94cdc409eb2a9fe36620dcccba
dest=${1:-${TMPDIR:-/tmp}/sdlc-opa}
mkdir -p "$dest"
curl -fsSL -o "$dest/opa" "https://github.com/open-policy-agent/opa/releases/download/v$VER/opa_linux_amd64_static"
echo "$SHA  $dest/opa" | sha256sum -c - >&2
chmod +x "$dest/opa"
echo "$dest/opa"

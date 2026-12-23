#!/bin/sh
# Runs on YOUR machine, never inside the container. Prints a 1-hour GitHub token for the agent App.
# Usage: agent-token.sh CLIENT_ID INSTALLATION_ID PRIVATE_KEY.pem REPO_NAME
set -eu
client=$1; inst=$2; key=$3; repo=$4
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
now=$(date +%s)
head=$(printf '{"alg":"RS256","typ":"JWT"}' | b64)
body=$(printf '{"iat":%s,"exp":%s,"iss":"%s"}' $((now - 60)) $((now + 540)) "$client" | b64)
sig=$(printf '%s.%s' "$head" "$body" | openssl dgst -sha256 -sign "$key" -binary | b64)
jwt="$head.$body.$sig"
[ "${DRY_RUN:-0}" = 1 ] && { echo "$jwt"; exit 0; }
printf 'header = "Authorization: Bearer %s"\n' "$jwt" |
  curl -fsS -K - -X POST -H 'Accept: application/vnd.github+json' \
    -d "{\"repositories\":[\"$repo\"]}" \
    "https://api.github.com/app/installations/$inst/access_tokens" |
  sed -n 's/.*"token": *"\([^"]*\)".*/\1/p'

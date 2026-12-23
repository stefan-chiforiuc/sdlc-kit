#!/bin/sh
# Turns the agent's patch into a branch and PR. Never runs the agent's code: this step holds the write token.
set -eu
. .agent-ci/trello.sh
id=$(jq -r .id .agent/card.json); name=$(jq -r .name .agent/card.json); url=$(jq -r .shortUrl .agent/card.json)
printf '%s' "$id" | grep -Eq '^[0-9a-f]{24}$' || { echo "Unexpected card id"; exit 1; }
stop() { comment "$id" "$1"; move "$id" "$LIST_NEEDS_INFO"; echo "$1"; exit "$2"; }

if [ ! -s .agent/change.patch ]; then
  q="no changes were made"; [ -s .agent/question.md ] && q=$(head -c 4000 .agent/question.md)
  stop "Agent needs input: $q" 0
fi
git checkout -q -b "agent/$id"
git apply --index --binary .agent/change.patch || stop "Agent patch did not apply: $build" 1

# The agent may not change its own controls or the CI that checks it.
bad=$(git diff --cached --name-only --no-renames | grep -Ei '^"?(bitbucket-pipelines\.yml|\.agent-ci/|\.agent/|\.bitbucket/|\.claude/|CLAUDE\.md|AGENTS\.md|CODEOWNERS)' || true)
[ -z "$bad" ] || stop "Agent tried to change protected files, a human must do this: $bad" 1

git -c user.name="agent" -c user.email="agent@invalid" commit -q -m "feat: $name" -m "Trello: $url"
git push -q origin "agent/$id"

[ -s .agent/summary.md ] || echo "The agent wrote no summary." > .agent/summary.md
pr=$(jq -n --arg t "$name" --arg b "agent/$id" --arg u "$url" --rawfile s .agent/summary.md \
    '{title: $t, source: {branch: {name: $b}}, close_source_branch: true, description: "Trello: \($u)\n\nWritten by an agent.\n\n\($s)"}' > /tmp/pr.json
  printf 'header = "Authorization: Bearer %s"\n' "$BITBUCKET_OAUTH_TOKEN" |
    curl -fsS -K - -H 'Content-Type: application/json' -d @/tmp/pr.json \
      "https://api.bitbucket.org/2.0/repositories/$BITBUCKET_REPO_FULL_NAME/pullrequests" | jq -r .links.html.href)
comment "$id" "Ready for review: $pr"
move "$id" "$LIST_REVIEW"

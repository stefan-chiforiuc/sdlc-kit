#!/bin/sh
# Takes the first card from the "Ready for agent" list.
set -eu
. .agent-ci/trello.sh
mkdir -p .agent
trello GET "/lists/$LIST_READY/cards?checklists=all" > /tmp/cards.json
[ "$(jq length /tmp/cards.json)" -gt 0 ] || { echo "No card is ready."; exit 1; }
jq '.[0]' /tmp/cards.json > /tmp/card.json
id=$(jq -r .id /tmp/card.json)
printf '%s' "$id" | grep -Eq '^[0-9a-f]{24}$' || { echo "Unexpected card id"; exit 1; }
move "$id" "$LIST_DOING"
comment "$id" "Agent started: $build"
jq '{id, name, shortUrl}' /tmp/card.json > .agent/card.json
jq -r '"# \(.name)\n\n\(.desc)\n", (.checklists[]? | "\n## \(.name)", (.checkItems[]? | "- [ ] \(.name)"))' /tmp/card.json > .agent/task.md

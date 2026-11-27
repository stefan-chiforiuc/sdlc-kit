#!/bin/sh
# Usage: sh tools/sync-dogfood.sh [repo-root]
# Copy the adapter's guard/spawn hooks and team agents into .claude/ and verify (human-run; the guard blocks agents).
set -e
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}; cd "$root"
a=adapters/agent/claude-code
mkdir -p .claude/hooks .claude/agents
for f in guard.sh spawn.sh; do cp "$a/$f" ".claude/hooks/$f"; cmp "$a/$f" ".claude/hooks/$f"; echo "synced .claude/hooks/$f"; done
for f in "$a"/agents/*.md "$a"/agents/specialists/*.md; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  [ "$b" = gate-reviewer.md ] && continue # the repo copy intentionally differs
  cp "$f" ".claude/agents/$b"; cmp "$f" ".claude/agents/$b"; echo "synced .claude/agents/$b"
done

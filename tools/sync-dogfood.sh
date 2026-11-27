#!/bin/sh
# Usage: sh tools/sync-dogfood.sh [repo-root]
# Copy the adapter's guard/spawn hooks and team agents into .claude/ (human-run; the guard blocks agents).
# Run it AFTER the PR merges, on the default branch: it refuses while the adapter dir differs from the default branch,
# so unreviewed guard/spawn/agent edits never reach live .claude/. Also fails on specialist/team name collisions
# and on stale .claude/agents files with no adapter source. The post-copy cmp only proves the copy succeeded.
set -e
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}; cd "$root"
a=adapters/agent/claude-code
def=$(git symbolic-ref -q --short refs/remotes/origin/HEAD || true); def=${def#origin/}; def=${def:-main}
git diff --quiet "$def" -- "$a" || { echo "refused: $a differs from $def; run after the PR merges, on $def" >&2; exit 1; }
for f in "$a"/agents/specialists/*.md; do
  [ -f "$f" ] || continue
  [ -f "$a/agents/$(basename "$f")" ] && { echo "refused: specialist $(basename "$f") collides with a team agent" >&2; exit 1; }
done
for f in .claude/agents/*.md; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  [ "$b" = gate-reviewer.md ] && continue
  [ -f "$a/agents/$b" ] || [ -f "$a/agents/specialists/$b" ] || { echo "refused: stale $f has no adapter source" >&2; exit 1; }
done
mkdir -p .claude/hooks .claude/agents
for f in guard.sh spawn.sh; do cp "$a/$f" ".claude/hooks/$f"; cmp "$a/$f" ".claude/hooks/$f"; echo "synced .claude/hooks/$f"; done
for f in "$a"/agents/*.md "$a"/agents/specialists/*.md; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  [ "$b" = gate-reviewer.md ] && continue # the repo copy intentionally differs
  cp "$f" ".claude/agents/$b"; cmp "$f" ".claude/agents/$b"; echo "synced .claude/agents/$b"
done

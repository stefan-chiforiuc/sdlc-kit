#!/bin/sh
# Usage: sh tools/clean-agent-work.sh [repo-root]
# Remove agent worktrees (.claude/worktrees/agent-*) and leftover worktree-agent-* branches.
# Keeps the current branch, main/master and claude/* branches.
set -e
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}; cd "$root"
for w in .claude/worktrees/agent-*; do
  [ -d "$w" ] || continue
  git worktree unlock "$w" 2>/dev/null || true
  git worktree remove --force "$w" && echo "removed worktree $w"
done
git worktree prune
cur=$(git symbolic-ref -q --short HEAD || true)
names=$(git for-each-ref --format='%(refname:short)' 'refs/heads/worktree-agent-*' | grep -vxF "$cur" | sort -u || true)
for b in $names; do git branch -D "$b" >/dev/null && echo "deleted branch $b"; done

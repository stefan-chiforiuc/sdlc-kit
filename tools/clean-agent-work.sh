#!/bin/sh
# Usage: sh tools/clean-agent-work.sh [--force] [repo-root]
# Remove agent worktrees (.claude/worktrees/agent-*) and leftover worktree-agent-* branches.
# Covers EVERY item's agent worktrees: run it only when no other item is in flight.
# Default is safe: skips locked or dirty worktrees, deletes branches with `git branch -d` (unmerged ones are reported and kept).
# --force: unlock, remove --force, branch -D (destroys uncommitted and unmerged work).
# Keeps the current branch, main/master and claude/* branches.
force=; [ "$1" = --force ] && { force=1; shift; }
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}; cd "$root" || exit 1
for w in .claude/worktrees/agent-*; do
  [ -d "$w" ] || continue
  if [ -z "$force" ]; then
    gd=$(git -C "$w" rev-parse --git-dir 2>/dev/null)
    [ -e "$gd/locked" ] && { echo "skipped (locked) $w"; continue; }
    [ -n "$(git -C "$w" status --porcelain 2>/dev/null)" ] && { echo "skipped (uncommitted changes) $w"; continue; }
    git worktree remove "$w" && echo "removed worktree $w" || echo "could not remove $w"
  else
    git worktree unlock "$w" 2>/dev/null
    git worktree remove --force "$w" && echo "removed worktree $w" || echo "could not remove $w"
  fi
done
git worktree prune
cur=$(git symbolic-ref -q --short HEAD)
d=-d; [ -n "$force" ] && d=-D
for b in $(git for-each-ref --format='%(refname:short)' 'refs/heads/worktree-agent-*' | grep -vxF "$cur" | sort -u); do
  if git branch $d "$b" >/dev/null 2>&1; then echo "deleted branch $b"; else echo "kept branch $b (unmerged or in use)"; fi
done
exit 0

#!/bin/sh
# Toil scripts (tools/sync-dogfood.sh, tools/clean-agent-work.sh) in a temp repo. Run: sh tests/toil.sh
root=$(cd "$(dirname "$0")/.." && pwd)
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t" || exit 1
a=adapters/agent/claude-code
mkdir -p $a/agents/specialists .claude/hooks .claude/agents
echo g >$a/guard.sh; echo s >$a/spawn.sh; echo d >$a/agents/developer.md; echo p >$a/agents/specialists/perf.md; echo new >$a/agents/gate-reviewer.md
echo keep >.claude/agents/gate-reviewer.md; echo old >.claude/hooks/guard.sh
sh "$root/tools/sync-dogfood.sh" "$t" >/dev/null && cmp -s $a/guard.sh .claude/hooks/guard.sh && cmp -s $a/spawn.sh .claude/hooks/spawn.sh \
  && cmp -s $a/agents/developer.md .claude/agents/developer.md && cmp -s $a/agents/specialists/perf.md .claude/agents/perf.md \
  && [ "$(cat .claude/agents/gate-reviewer.md)" = keep ] && ok "sync-dogfood copies, skips gate-reviewer" || bad "sync-dogfood"
git init -q -b main . && git config user.email t@t && git config user.name t && git add -A && git commit -qm init
git worktree add -q .claude/worktrees/agent-x -b worktree-agent-x
git worktree add -q .claude/worktrees/agent-y -b worktree-agent-y; git worktree lock .claude/worktrees/agent-y
git branch worktree-agent-z; git branch claude/keep
sh "$root/tools/clean-agent-work.sh" "$t" >/dev/null 2>&1 && [ ! -d .claude/worktrees/agent-x ] && [ ! -d .claude/worktrees/agent-y ] \
  && [ -z "$(git branch --list 'worktree-agent-*')" ] && git rev-parse -q --verify main >/dev/null && git rev-parse -q --verify claude/keep >/dev/null \
  && ok "clean-agent-work removes worktrees and branches, keeps main and claude/*" || bad "clean-agent-work"
exit $fail

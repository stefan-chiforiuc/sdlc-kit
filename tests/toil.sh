#!/bin/sh
# Toil scripts (tools/sync-dogfood.sh, tools/clean-agent-work.sh) in a temp repo. Run: sh tests/toil.sh
root=$(cd "$(dirname "$0")/.." && pwd)
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t" || exit 1
a=adapters/agent/claude-code; S="sh $root/tools/sync-dogfood.sh $t"; C="sh $root/tools/clean-agent-work.sh"
mkdir -p $a/agents/specialists .claude/hooks .claude/agents
echo g >$a/guard.sh; echo s >$a/spawn.sh; echo d >$a/agents/developer.md; echo p >$a/agents/specialists/perf.md; echo new >$a/agents/gate-reviewer.md
echo keep >.claude/agents/gate-reviewer.md; echo old >.claude/hooks/guard.sh
git init -q -b main . && git config user.email t@t && git config user.name t && git config core.autocrlf false && git add -A && git commit -qm init || { bad "temp repo setup"; exit 1; }
# sync-dogfood
$S >/dev/null && cmp -s $a/guard.sh .claude/hooks/guard.sh && cmp -s $a/spawn.sh .claude/hooks/spawn.sh \
  && cmp -s $a/agents/developer.md .claude/agents/developer.md && cmp -s $a/agents/specialists/perf.md .claude/agents/perf.md \
  && [ "$(cat .claude/agents/gate-reviewer.md)" = keep ] && ok "sync-dogfood copies, skips gate-reviewer" || bad "sync-dogfood"
# refused PATTERN: sync-dogfood must exit non-zero AND say why on stderr (an unrelated failure must not pass these tests)
refused() { out=$($S 2>&1 >/dev/null); rc=$?; [ $rc -ne 0 ] && printf '%s' "$out" | grep -q "$1"; }
echo changed >>$a/guard.sh; echo old >.claude/hooks/guard.sh
refused "differs from main" && [ "$(cat .claude/hooks/guard.sh)" = old ] && ok "sync-dogfood refuses when adapter differs from main (and changes nothing)" || bad "sync refuse on adapter diff"
git checkout -q -- $a
echo x >.claude/agents/stale.md
refused "stale .claude/agents/stale.md has no adapter source" && ok "sync-dogfood fails on a stale .claude/agents file, naming it" || bad "sync stale"
mv .claude/agents/stale.md "$t/stale.gone"
echo c >$a/agents/specialists/developer.md; git add -A; git commit -qm collide
refused "specialist developer.md collides with a team agent" && ok "sync-dogfood fails on specialist/team name collision, naming it" || bad "sync collision"
git reset -q --hard HEAD~1
# G1: an untracked, never-reviewed agent file must not slip past the git diff check
echo evil >$a/agents/evil.md
refused "untracked files under $a" && [ ! -e .claude/agents/evil.md ] && ok "sync-dogfood refuses untracked files in the adapter dir (nothing installed)" || bad "sync untracked"
mv $a/agents/evil.md "$t/evil.gone"
# G2: compare with origin/<default>, not local main
o=$(mktemp -d); git init -q --bare "$o/r.git" && git remote add origin "$o/r.git" && git push -q origin main 2>/dev/null && git remote set-head origin main >/dev/null 2>&1
echo unreviewed >>$a/guard.sh; git add -A; git commit -qm "local, never pushed"
refused "differs from origin/main" && ok "sync-dogfood refuses an adapter edit that is only committed locally (not on origin/main)" || bad "sync local-only commit"
git reset -q --hard origin/main
git checkout -q -b rev && echo reviewed >>$a/guard.sh && git add -A && git commit -qm reviewed && git push -q origin rev:main 2>/dev/null
$S >/dev/null 2>&1 && cmp -s $a/guard.sh .claude/hooks/guard.sh && ok "sync-dogfood accepts content that is on origin/main even when local main is stale" || bad "sync stale local main"
git checkout -q main && git branch -q -D rev
# clean-agent-work
W=.claude/worktrees
has() { git rev-parse -q --verify "$1" >/dev/null; }
git worktree add -q $W/agent-c -b worktree-agent-c && git worktree add -q $W/agent-x -b worktree-agent-x \
  && git worktree add -q $W/agent-y -b worktree-agent-y && git worktree lock $W/agent-y \
  && git worktree add -q $W/agent-u -b worktree-agent-u && git -C $W/agent-u commit -q --allow-empty -m u \
  && git worktree add -q $W/human-x -b human-x && echo dirty >$W/agent-x/f \
  && git branch worktree-agent-z && git branch claude/keep \
  && [ -d $W/agent-x ] && [ -d $W/agent-y ] && [ -e "$(git -C $W/agent-y rev-parse --git-dir)/locked" ] \
  && has worktree-agent-x && has worktree-agent-y && has worktree-agent-z && has claude/keep \
  && ok "clean setup" || bad "clean setup"
$C "$t" >/dev/null 2>&1 && [ ! -d $W/agent-c ] && [ -d $W/agent-x ] && [ -d $W/agent-y ] && [ ! -d $W/agent-u ] \
  && ! has worktree-agent-c && ! has worktree-agent-z && has worktree-agent-x && has worktree-agent-y \
  && has worktree-agent-u && [ -d $W/human-x ] && has human-x && has main && has claude/keep \
  && ok "clean (no --force): clean worktree and merged branches go; dirty, locked, unmerged, non-agent stay" || bad "clean without --force"
git checkout -q -b worktree-agent-cur
$C --force "$t" >/dev/null 2>&1 && [ ! -d $W/agent-x ] && [ ! -d $W/agent-y ] && ! has worktree-agent-x && ! has worktree-agent-y \
  && ! has worktree-agent-u && [ -d $W/human-x ] && has human-x && has main && has claude/keep && has worktree-agent-cur \
  && [ "$(git symbolic-ref --short HEAD)" = worktree-agent-cur ] && ok "clean --force removes dirty, locked, unmerged; keeps current branch, main, claude/*, non-agent" || bad "clean --force"
exit $fail

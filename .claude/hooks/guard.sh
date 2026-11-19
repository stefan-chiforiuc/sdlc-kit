#!/bin/sh
# PreToolUse guard: blocks pushes to default branches, --no-verify, PR merges via CLI.
# Reads the tool-call JSON on stdin; exit 2 blocks and shows stderr to the agent.
in=$(cat)
block() { echo "guard: $1" >&2; exit 2; }
case "$in" in *"git push"*)
  printf '%s' "$in" | grep -Eq 'git push[^"]*( |:)(main|master)( |"|$)' && block "no pushes to main/master; use a branch + PR" ;;
esac
printf '%s' "$in" | grep -q -- '--no-verify' && block "--no-verify is not allowed"
printf '%s' "$in" | grep -Eq 'gh pr (merge|review --approve)' && block "agents cannot merge or approve"
printf '%s' "$in" | grep -Eq 'apply\.sh[^"]* apply' && block "agents cannot apply platform rulesets; a human admin runs apply"
exit 0

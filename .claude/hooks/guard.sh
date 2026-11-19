#!/bin/sh
# Claude Code PreToolUse guard (matcher: Bash and Edit|Write). Reads the tool-call JSON on stdin.
# exit 2 = block (stderr shown to the agent); JSON on stdout with permissionDecision "ask" = prompt a human; exit 0 = no opinion.
# Heuristic text matching, NOT a security boundary: server-side rules are the real gate (docs/04-tooling.md).
in=$(cat)
block() { echo "guard: $1" >&2; exit 2; }
ask() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$1"; exit 0; }

# ---- file tools (Edit, Write, ...): path protection
fp=$(printf '%s' "$in" | sed -n 's/.*"file_path" *: *"\([^"]*\)".*/\1/p' | head -1)
if [ -n "$fp" ]; then
  p=$(printf '%s' "$fp" | sed 's#\\\\#/#g' | tr 'A-Z' 'a-z')
  case "/$p" in *"/../"*|*"/.."|*"/./"*) block "path with . or .. segments is not allowed; use a normalized path" ;; esac
  case "/$p" in
    */.sdlc/*|*/.claude/settings.json|*/.claude/settings.local.json|*/.claude/hooks/*|*/.git/*) block "protected path ($fp): ask a human to change kit, guard, settings or git config" ;;
    */codeowners|*/.github/*|*/agents.md|*/claude.md|*/.claude/skills/*|*/.claude/agents/*|*/.cursor/*) ask "Sensitive path: $fp. A human must approve." ;;
  esac
  exit 0
fi

# ---- Bash: command text
case "$in" in *'"command"'*) ;; *) exit 0 ;; esac
has() { printf '%s' "$in" | grep -Eq -- "$1"; }
def=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
for b in main master ${def:+"$def"}; do
  has "git push[^\"]*[ :]$b( |\"|$)" && block "no pushes to $b; use a branch + PR"
done
has 'git push[^"]*( --force| -f( |")|--force-with-lease)' && block "no force pushes"
has '--no-verify' && block "skipping hooks is not allowed"
has 'git commit[^;&|"]* -[A-Za-z]*n[A-Za-z]*( |")' && block "git commit -n skips hooks"
has 'core\.hookspath|core\.hooksPath' && block "do not change core.hooksPath"
has 'gh pr (merge|review[^"]*--approve)|pulls/[0-9]+/(merge|reviews)' && block "agents cannot merge or approve"
has 'apply\.sh[^"]* apply' && block "agents cannot apply platform rulesets; a human admin runs apply"
has '(>|>>|tee|sed -i|rm|mv|cp|ln|chmod|truncate)[^";&|]*(\.sdlc/|\.claude/settings|\.claude/hooks|\.git/hooks)' && block "shell write to a protected path; ask a human"
exit 0

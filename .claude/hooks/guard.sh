#!/bin/sh
# Claude Code PreToolUse guard (matcher: Bash and Edit|Write|NotebookEdit). Reads the tool-call JSON on stdin.
# exit 2 = block (stderr shown to the agent); JSON on stdout with permissionDecision "ask" = prompt a human; exit 0 = no opinion.
# Heuristic parsing, NOT a security boundary: server-side rules are the real gate (docs/04-tooling.md). Known gaps: docs/11-agent-adapters.md.
in=$(cat)
block() { echo "guard: $1" >&2; exit 2; }
ask() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$1"; exit 0; }
top=$(git rev-parse --show-toplevel 2>/dev/null)
# json_str KEY: value of a JSON string field, escape-aware (\" and \\ inside the value)
json_str() { printf '%s' "$in" | sed -nE "s/.*\"$1\" *: *\"(([^\"\\\\]|\\\\.)*)\".*/\\1/p" | head -1; }

# ============ file tools (Edit, Write, NotebookEdit): path protection
fp=$(json_str file_path)
[ -n "$fp" ] || fp=$(json_str notebook_path)
if [ -n "$fp" ]; then
  case "$fp" in *'\u'*|*'\U'*) block "escaped characters in a path are not allowed" ;; esac
  p=$(printf '%s' "$fp" | sed 's#\\\\#/#g; s#\\"#"#g' | tr 'A-Z' 'a-z' | tr -s '/')
  case "$p" in "~"*) block "paths starting with ~ are not allowed; use a normalized path" ;; esac
  case "/$p/" in *"/../"*|*"/./"*) block "path with . or .. segments is not allowed; use a normalized path" ;; esac
  case "/$p/" in
    */.sdlc/*|*/.claude/settings.json/|*/.claude/settings.local.json/|*/.claude/hooks/*|*/.git/*|*/.gitmodules/|*/.mcp.json/) block "protected path ($fp): ask a human to change kit, guard, settings or git config" ;;
    */codeowners/|*/.github/*|*/agents.md/|*/claude.md/|*/.claude/skills/*|*/.claude/agents/*|*/.cursor/*) ask "Sensitive path: $fp. A human must approve." ;;
  esac
  # project-specific extra paths that need a human (one prefix per line, lowercase, e.g. core/policy/); the file lives in protected .sdlc/
  if [ -n "$top" ] && [ -f "$top/.sdlc/guard-ask-paths" ]; then
    while IFS= read -r pre; do
      case "$pre" in ''|'#'*) continue ;; esac
      case "/$p/" in *"/$pre"*) ask "Sensitive path (project rule): $fp. A human must approve." ;; esac
    done < "$top/.sdlc/guard-ask-paths"
  fi
  exit 0
fi

# ============ Bash: command text
case "$in" in *'"command"'*) ;; *) exit 0 ;; esac
raw=$(json_str command)
[ -n "$raw" ] || exit 0
case "$raw" in *'\u'*|*'\U'*) block "escaped characters in a command are not allowed" ;; esac
# unescape; newlines become ' ; ' so each line is its own segment
n=$(printf '%s' "$raw" | sed 's/\\"/"/g; s/\\\\/\\/g; s/\\n/ ; /g; s/\\t/ /g')
def=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
cur=$(git symbolic-ref --quiet --short HEAD 2>/dev/null)
is_prot() { for b in main master $def; do [ "$1" = "$b" ] && return 0; done; return 1; }
sq="'"
# drop commit-message payloads (-m "...") so their words are not read as flags or paths
strip_msg() { sed -E "s/(-m|--message)[ =]*(\"[^\"]*\"|${sq}[^${sq}]*${sq})//g"; }
tmp=$(mktemp) || block "mktemp failed"; trap 'rm -f "$tmp"' EXIT
printf '%s\n' "$n" | awk '{ gsub(/&&|\|\||[;|&]/, "\n"); print }' > "$tmp"

set -f
while IFS= read -r seg; do
  # normalise \git and /path/to/git to git
  segn=$(printf '%s' "$seg" | sed -E 's#(^|[[:space:]])\\?([^[:space:]]*/)?git([[:space:]]|$)#\1git\3#g')
  words=$(printf '%s' "$segn" | tr -d "\"'\`")" "
  case " $words" in *" git "*) ;; *) continue ;; esac
  fwords=$(printf '%s' "$segn" | strip_msg | tr -d "\"'\`")" "
  for w in $fwords; do case "$w" in --no-v*) block "skipping hooks is not allowed" ;; esac; done
  case " $fwords" in *" commit "*) for w in $fwords; do case "$w" in --*) ;; -*n*) block "short flag n on commit skips hooks" ;; esac; done ;; esac
  case " $words" in *" push "*)
    is_prot "$cur" && block "current branch '$cur' is protected; push from a feature branch"
    after=${words#* push }
    for w in $after; do
      case "$w" in
        --mi*|--de*|--al*|--pr*|-d) block "$w pushes can rewrite or delete protected branches" ;;
        --forc*|+*) block "no force pushes or + refspecs" ;;
        --*) ;;
        -*f*) block "no force pushes (short flag containing f)" ;;
        *'$'*|*'('*|*'*'*|*'?'*|*'['*|*'{'*|*'\'*) block "dynamic or pattern push targets are not allowed" ;;
      esac
      t=${w##*:}; t=${t#refs/heads/}
      is_prot "$t" && block "no pushes to '$t'; use a branch + PR"
    done ;;
  esac
done < "$tmp"
set +f

has() { printf '%s' "$n" | grep -Eqi -- "$1"; }
has 'core\.hookspath|GIT_CONFIG' && block "do not change git hook configuration (core.hooksPath / GIT_CONFIG*)"
has 'gh +pr +merge|gh +pr +review[^|;&]*( --a| -[A-Za-z]*a)|pulls/[0-9]+/(merge|reviews)' && block "agents cannot merge or approve"
has 'gh +api[^|;&]*graphql[^|;&]*(mergePullRequest|addPullRequestReview|enablePullRequestAutoMerge|approve)' && block "agents cannot merge or approve (GraphQL)"
if has '(gh +api|curl|wget)[^|;&]*(rulesets|/protection|/environments)' && has '(-X|--request|--method)[ =]*(PUT|PATCH|POST|DELETE)| -[fFdT]| --(data|field|raw-field|input|json|upload-file)'; then block "agents cannot change rulesets, branch protection or deployment environments"; fi
has 'apply\.sh[^|;&]* apply' && block "agents cannot apply platform rulesets; a human admin runs apply"

# writes to protected paths from the shell: block-level (.sdlc, .claude, .git, mcp config) and ask-level (CODEOWNERS, .github, AGENTS.md, CLAUDE.md, .cursor)
# redirects to /dev/null, fd duplication (2>&1) and commit-message payloads are not writes
nn=$(printf '%s' "$n" | strip_msg | sed 's#[0-9]*>> */dev/null##g; s#[0-9]*> */dev/null##g; s/[0-9]*>&[0-9-]//g')
nnhas() { printf '%s' "$nn" | grep -Eq -- "$1"; }
wverb='(^|[[:space:];|&(/])(rm|mv|cp|ln|chmod|chown|truncate|dd|install|rsync|patch|tee|perl|python3?|ruby|node|php|touch|mkdir|vim?|nano|emacs|sponge|unlink|ed|unzip|tar|gunzip|gzip)([[:space:];|&)]|$)|sed[^|;&]* -[A-Za-z]*i|awk[^|;&]* -i|find[^|;&]* -delete|git +(checkout|restore|apply|am|reset|clean|rm|mv|stash)|(curl|wget)[^|;&]* (-[A-Za-z]*[oO]|--output)'
prot='\.(sdlc|claude|git)([^A-Za-z0-9_-]|$)|\.gitmodules|\.mcp\.json'
sens='CODEOWNERS|\.github/|AGENTS\.md|CLAUDE\.md|\.cursor'
if nnhas "(^|[^A-Za-z0-9_.-])\\.(sdlc|claude|git)([^A-Za-z0-9_-]|\$)|\\.gitmodules|\\.mcp\\.json"; then
  if nnhas "$wverb" || nnhas ">>?[[:space:]]*[^[:space:]|;&]*($prot)" || { nnhas "(cd|pushd)[[:space:]]+[^[:space:];&|]*\\.(sdlc|claude|git)([^A-Za-z0-9_-]|\$)" && nnhas '>'; }; then
    block "possible write to a protected path (.sdlc, .claude, .git, mcp config) from the shell; ask a human"
  fi
fi
if nnhas "$sens"; then
  if nnhas "$wverb" || nnhas ">>?[[:space:]]*[^[:space:]|;&]*($sens)"; then
    ask "Shell command may modify a sensitive file (CODEOWNERS, .github, AGENTS.md, CLAUDE.md, .cursor). A human must approve."
  fi
fi
exit 0

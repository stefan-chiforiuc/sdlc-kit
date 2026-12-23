#!/bin/sh
# SDLC kit installer (Linux, Git Bash). Needs only sh, git, and sha256sum (or shasum).
# Usage: sh installer/sdlc.sh init|check [--target DIR] [--profile team|small|solo] [--platform github|gitlab|none]
#          [--agent claude,copilot,cursor,codex] [--owners @org/team] [--team core|full|none] [--license none] [--dry-run] [--force] [--no-hooks]
# init is non-destructive: your files are never overwritten; kit files in .sdlc/ are updated only if you have not modified them.
kit=$(cd "$(dirname "$0")/.." && pwd)
die() { echo "sdlc: $*" >&2; exit 1; }
nl='
'
valid() { case "$1" in *"$nl"*) return 1 ;; esac; printf '%s' "$1" | grep -Eq "$2"; }
# CODEOWNERS is last-match-wins: the last rule that matches .sdlc/ must have an owner
# covers FILE [1 = GitLab]. GitLab: only rules before the first [Section] count, a directory rule must end in "/". A "!" exclusion fails closed,
# and so does a malformed heading: GitLab ignores it and adds the entries below it to the rules above
covers() { awk -v gl="${2:-0}" '
  # codeowners-rule
  { sub(/\r$/, "") }
  gl && /^\^?\[[^]]*[A-Za-z0-9][^]]*\](\[[0-9]+\])?([[:space:]]+[@A-Za-z0-9_.\/+ \t-]*)?$/ { exit }
  gl && /^[[:space:]]*(!|\^?\[)/ { excl=1; next }
  !/^[[:space:]]*#/ && NF { p=$1; o=($2 ~ /^@./) ? 1 : 0
    if (p=="*" || (p ~ /^(\*\*\/|\/)?\.sdlc(\/(\*\*)?)?$/ && (!gl || p ~ /\/$/))) { seen=1; last=o; narrow=0 }
    else if (p ~ /^(\*\*\/|\/)?\.sdlc(\/|$)/ && !o) narrow=1 }
  END { exit !(seen && last && !narrow && !excl) }
  # codeowners-rule-end
  ' "$1"; }
# where each platform looks for CODEOWNERS, first match wins
co_files() { if [ "$1" = gitlab ]; then echo "CODEOWNERS docs/CODEOWNERS .gitlab/CODEOWNERS"; else echo ".github/CODEOWNERS CODEOWNERS docs/CODEOWNERS"; fi; }
has_owner() { awk -v a="$2" '{ sub(/\r$/, "") } !/^[[:space:]]*#/ { for (i=2;i<=NF;i++) if (tolower($i)==tolower(a)) f=1 } END { exit !f }' "$1"; }
has_agent() { case ",$agent," in *",$1,"*) return 0 ;; esac; return 1; }
# remote_host URL: lower-case host of a remote (https://, ssh://, git@host:path); empty for local paths. The host decides, never the path.
remote_host() {
  case "$1" in
    *"$nl"*|[Ff][Ii][Ll][Ee]://*) return 0 ;;
    *://*) _h=${1#*://}; _h=${_h%%[/?#\\]*}; _h=${_h##*@}; _h=${_h%%:*} ;;
    *:*) _h=${1%%:*}; case "$_h" in */*|*\\*) return 0 ;; esac; _h=${_h##*@} ;;
    *) return 0 ;;
  esac
  printf '%s' "$_h" | tr 'A-Z' 'a-z'
}
# platform_of HOST: exact hosts, the ssh-over-443 hosts, and ssh aliases such as github.com-work (no further dot, so github.com-x.example is not one)
platform_of() {
  if valid "$1" '^((www|ssh)\.)?github\.com([_-][a-z0-9_-]+)?$'; then echo github
  elif valid "$1" '^((www|altssh)\.)?gitlab\.com([_-][a-z0-9_-]+)?$'; then echo gitlab
  elif valid "$1" '^((ssh\.)?dev\.azure\.com|[a-z0-9-]+\.visualstudio\.com)$'; then echo azure-devops
  elif valid "$1" '^((www|altssh)\.)?bitbucket\.org([_-][a-z0-9_-]+)?$'; then echo bitbucket
  else echo none; fi
}
need() { [ $# -ge 2 ] || die "missing value for $1"; }

cmd=$1; [ -n "$cmd" ] && shift
target=.; profile=""; platform=""; agent=""; team=""; owners=""; license=""; dry=0; force=0; nohooks=0
while [ $# -gt 0 ]; do
  case "$1" in
    --target) need "$@"; target=$2; shift 2 ;;
    --profile) need "$@"; profile=$2; shift 2 ;;
    --platform) need "$@"; platform=$2; shift 2 ;;
    --agent) need "$@"; agent=$2; shift 2 ;;
    --team) need "$@"; team=$2; shift 2 ;;
    --owners) need "$@"; owners=$2; shift 2 ;;
    --license) need "$@"; license=$2; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --force) force=1; shift ;;
    --no-hooks) nohooks=1; shift ;;
    *) die "unknown option $1" ;;
  esac
done
[ -d "$target" ] || die "target not found: $target"
target=$(cd "$target" && pwd)
[ "$target" != "$kit" ] || die "target is the kit itself; run it against your project"
git -C "$target" rev-parse --git-dir >/dev/null 2>&1 || die "target is not a git repository"

hash() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1; else die "sha256sum or shasum required"; fi; }
manifest="$target/.sdlc/MANIFEST"
# refuse to write through symlinks: no existing path component under the target may be a symlink
nolink() {
  _p=$target; _ifs=$IFS; IFS=/; set -f # nosemgrep: bash.lang.security.ifs-tampering.ifs-tampering
  for _c in $1; do _p="$_p/$_c"; if [ -L "$_p" ]; then IFS=$_ifs; set -- "$_p"; die "refusing: $1 is a symlink"; fi; done # nosemgrep: bash.lang.security.ifs-tampering.ifs-tampering
  IFS=$_ifs; set +f; return 0 # nosemgrep: bash.lang.security.ifs-tampering.ifs-tampering
}
oldhash() { [ -f "$manifest" ] && awk -v f="$1" '$2==f{print $1; exit}' "$manifest"; }

created=0; updated=0; kept=0; skipped=0; todo=""
newm=$(mktemp) || die "mktemp failed"; trap 'rm -f "$newm"' EXIT INT TERM HUP
say() { if [ $dry -eq 1 ]; then echo "[dry-run] $*"; else echo "$*"; fi; }
add_todo() { todo="$todo$nl  - $1"; }
write() { # src rel [x]
  [ $dry -eq 1 ] && return 0
  mkdir -p "$(dirname "$target/$2")" && cp "$1" "$target/$2" || die "write failed: $2"
  [ "$3" = x ] && chmod +x "$target/$2"; return 0
}
# put KIND SRC REL [x]   KIND: managed | config | root
put() {
  kind=$1; src=$2; rel=$3; x=$4; dst="$target/$rel"; nolink "$rel"; sh_=$(hash "$src")
  case $kind in
    managed)
      if [ ! -e "$dst" ]; then say "COPY   $rel"; write "$src" "$rel" "$x"; created=$((created+1)); echo "$sh_  $rel" >> "$newm"
      else cur=$(hash "$dst"); old=$(oldhash "$rel")
        if [ "$cur" = "$sh_" ]; then echo "$sh_  $rel" >> "$newm"
        elif [ "$cur" = "$old" ] || [ $force -eq 1 ]; then say "UPDATE $rel"; write "$src" "$rel" "$x"; updated=$((updated+1)); echo "$sh_  $rel" >> "$newm"
        else say "KEEP   $rel (modified locally; --force to restore)"; kept=$((kept+1)); echo "${old:-$sh_}  $rel" >> "$newm"; fi
      fi ;;
    config)
      if [ ! -e "$dst" ] || [ $force -eq 1 ]; then say "COPY   $rel"; write "$src" "$rel" "$x"; created=$((created+1))
      else say "KEEP   $rel (your config)"; kept=$((kept+1)); fi ;;
    root)
      if [ ! -e "$dst" ]; then say "COPY   $rel"; write "$src" "$rel" "$x"; created=$((created+1))
      else say "SKIP   $rel (exists; not overwritten)"; skipped=$((skipped+1)); fi ;;
  esac
}

if [ "$cmd" = init ]; then
  # --- detect
  noadapter=""; pnote=""
  if [ -z "$platform" ]; then
    rhost=$(remote_host "$(git -C "$target" remote get-url origin 2>/dev/null)"); platform=$(platform_of "$rhost")
    # an unrecognised host (ssh alias, self-hosted) never silently drops the adapter that is already installed
    if [ "$platform" = none ]; then
      pcfg=$(sed -n 's/^platform=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
      case "$pcfg" in github|gitlab) platform=$pcfg; pnote="NOTE: platform=$pcfg kept from .sdlc/config (origin's host does not say; change it with --platform)" ;;
        *) [ -z "$rhost" ] || pnote="NOTE: origin's host '$(printf '%s' "$rhost" | tr -c 'a-z0-9._-' '?')' is not a known platform: no server-side gate is configured. If it is GitHub or GitLab under another name, pass --platform" ;; esac
    fi
    [ "$platform" = none ] || [ -f "$kit/adapters/platform/$platform/manifest.yml" ] || { noadapter=$platform; platform=none; }
  fi
  case "$platform" in github|gitlab|azure-devops|bitbucket|none) ;; *) die "unsupported platform: $platform" ;; esac
  [ "$platform" = none ] || [ -f "$kit/adapters/platform/$platform/manifest.yml" ] || die "no adapter for $platform yet"
  if [ -z "$profile" ]; then profile=$(awk '/^defaults:/{d=1} d&&/profile:/{print $2; exit}' "$kit/core/policy/profiles.yml"); fi
  valid "$profile" '^(team|small|solo)$' || die "profile must be team, small or solo"
  [ -z "$owners" ] || valid "$owners" '^@[A-Za-z0-9._/-]+$' || die "--owners must look like @org/team or @user"
  [ -z "$license" ] || valid "$license" '^none$' || die "--license only accepts 'none' (opt out of the LICENSE gate)"
  [ -n "$license" ] || license=$(sed -n 's/^license=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  [ -n "$agent" ] || agent=$(sed -n 's/^agent=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  [ "$agent" = none ] && agent=""
  [ -z "$agent" ] || valid "$agent" '^(claude|copilot|cursor|codex)(,(claude|copilot|cursor|codex))*$' || die "unsupported --agent (supported, comma separated: claude,copilot,cursor,codex)"
  [ -n "$team" ] || team=$(sed -n 's/^team=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  if [ -z "$team" ]; then if has_agent claude; then team=core; else team=none; fi; fi
  valid "$team" '^(core|full|none)$' || die "--team must be core, full or none"
  stack=""
  for m in package.json:node pyproject.toml:python requirements.txt:python go.mod:go pom.xml:java build.gradle:java Cargo.toml:rust; do
    [ -e "$target/${m%%:*}" ] && case ",$stack," in *",${m##*:},"*) ;; *) stack="$stack${stack:+,}${m##*:}" ;; esac
  done
  ls "$target"/*.csproj "$target"/*.sln >/dev/null 2>&1 && stack="$stack${stack:+,}dotnet"
  echo "sdlc init: target=$target platform=$platform profile=$profile stack=${stack:-unknown} agent=${agent:-none} team=$team"
  [ -z "$pnote" ] || echo "$pnote"
  [ -z "$noadapter" ] || echo "NOTE: origin is on $noadapter, but this kit has no $noadapter adapter yet: no server-side gate is configured (docs/17)"

  for g in .claude .claude/settings.json .claude/skills .claude/skills/pr-ready .claude/skills/pr-ready/SKILL.md .claude/skills/verify-tool .claude/skills/verify-tool/SKILL.md .claude/skills/sdlc-tailor .claude/skills/sdlc-tailor/SKILL.md .sdlc/generator .sdlc/generator/inspect.sh .sdlc/generator/procedure.md .claude/agents .claude/agents/gate-reviewer.md .cursor .cursor/rules .cursor/rules/sdlc.mdc .github/copilot-instructions.md .sdlc/agents .sdlc/team .sdlc/team/roles.yml .sdlc/team/lanes.yml .sdlc/team/specialists.yml .sdlc/release .sdlc/release/allowed_signers .sdlc .sdlc/MANIFEST .sdlc/config .sdlc/.gitignore .sdlc/.gitattributes AGENTS.md CLAUDE.md CODEOWNERS .github .github/CODEOWNERS docs/CODEOWNERS .github/PULL_REQUEST_TEMPLATE.md .github/ISSUE_TEMPLATE .github/ISSUE_TEMPLATE/task.md .github/ISSUE_TEMPLATE/break-glass.md .gitlab .gitlab/CODEOWNERS .gitlab/merge_request_templates .gitlab/merge_request_templates/Default.md .gitlab/issue_templates .gitlab/issue_templates/task.md .gitlab/issue_templates/break-glass.md; do nolink "$g"; done
  # team agent and specialist files: names come from the kit, so a symlink there is refused before anything is written
  for f in "$kit"/adapters/agent/claude-code/agents/*.md "$kit"/adapters/agent/claude-code/agents/specialists/*.md; do [ -f "$f" ] && nolink ".claude/agents/$(basename "$f")"; done
  # --- managed kit files (.sdlc/)
  for f in "$kit"/core/gates/*.sh; do put managed "$f" ".sdlc/gates/$(basename "$f")" x; done
  for f in release.sh verify.sh audit-report.sh; do put managed "$kit/core/release/$f" ".sdlc/release/$f" x; done
  put config "$kit/core/release/allowed_signers" ".sdlc/release/allowed_signers"
  for f in commit-msg pre-commit pre-push; do put managed "$kit/core/hooks/$f" ".sdlc/hooks/$f" x; done
  for f in gates.yml pr.rego pr_test.rego; do put managed "$kit/core/policy/$f" ".sdlc/policy/$f"; done
  if [ "$platform" != none ]; then
    for f in "$kit"/adapters/platform/$platform/*; do
      case "$f" in *.sh) put managed "$f" ".sdlc/adapters/$platform/$(basename "$f")" x ;; *) put managed "$f" ".sdlc/adapters/$platform/$(basename "$f")" ;; esac
    done
  fi
  put managed "$kit/VERSION" ".sdlc/VERSION"
  put managed "$kit/generator/inspect.sh" ".sdlc/generator/inspect.sh" x
  put managed "$kit/generator/procedure.md" ".sdlc/generator/procedure.md"
  if [ "$team" != none ]; then
    for f in roles.yml lanes.yml specialists.yml; do put managed "$kit/core/team/$f" ".sdlc/team/$f"; done
  fi
  # templates (reference copies)
  for f in AGENTS.md CODEOWNERS .github/PULL_REQUEST_TEMPLATE.md .github/ISSUE_TEMPLATE/task.md .github/ISSUE_TEMPLATE/break-glass.md; do put managed "$kit/core/templates/$f" ".sdlc/templates/$f"; done
  # user config: profiles.yml with chosen profile (copy only if absent)
  pt=$(mktemp) && sed "/^defaults:/,\$ s/^\\(  profile:\\) .*/\\1 $profile/" "$kit/core/policy/profiles.yml" > "$pt"
  put config "$pt" ".sdlc/policy/profiles.yml"; rm -f "$pt"
  if [ ! -e "$target/.sdlc/.gitignore" ]; then say "COPY   .sdlc/.gitignore"; if [ $dry -eq 0 ]; then mkdir -p "$target/.sdlc" && printf 'out/\n' > "$target/.sdlc/.gitignore"; fi; created=$((created+1)); fi
  # keep LF endings for everything we install (CRLF breaks sh hooks/gates on Windows)
  if [ ! -e "$target/.sdlc/.gitattributes" ]; then say "COPY   .sdlc/.gitattributes"; if [ $dry -eq 0 ]; then printf '* text eol=lf\n' > "$target/.sdlc/.gitattributes"; fi; created=$((created+1)); fi

  # --- project files (never overwritten)
  put root "$kit/core/templates/AGENTS.md" "AGENTS.md"
  if [ "$platform" = gitlab ]; then
    put root "$kit/core/templates/.github/PULL_REQUEST_TEMPLATE.md" ".gitlab/merge_request_templates/Default.md"
    # GitLab shows a template as it is: leave out GitHub's front matter
    for f in task break-glass; do
      ct=$(mktemp) && awk '{ sub(/\r$/, "") } NR==1 && $0=="---" { fm=1; next } fm { if ($0=="---") fm=0; next } { print }' "$kit/core/templates/.github/ISSUE_TEMPLATE/$f.md" > "$ct"
      put root "$ct" ".gitlab/issue_templates/$f.md"; rm -f "$ct"
    done
  else
    put root "$kit/core/templates/.github/PULL_REQUEST_TEMPLATE.md" ".github/PULL_REQUEST_TEMPLATE.md"
    put root "$kit/core/templates/.github/ISSUE_TEMPLATE/task.md" ".github/ISSUE_TEMPLATE/task.md"
    put root "$kit/core/templates/.github/ISSUE_TEMPLATE/break-glass.md" ".github/ISSUE_TEMPLATE/break-glass.md"
  fi
  gl=0; [ "$platform" != gitlab ] || gl=1
  hasco=""; for c in $(co_files "$platform"); do [ -e "$target/$c" ] && hasco=1; done
  if [ -n "$hasco" ]; then say "SKIP   CODEOWNERS (exists)"; skipped=$((skipped+1))
    for c in $(co_files "$platform"); do [ -f "$target/$c" ] && { covers "$target/$c" $gl || add_todo "add '/.sdlc/ @owner' to $c so kit changes need an owner's review"; break; }; done
  elif [ -n "$owners" ]; then
    ct=$(mktemp) && sed "s#@REPLACE-ME/maintainers#$owners#" "$kit/core/templates/CODEOWNERS" | grep -v '^# Replace' > "$ct"
    if [ $gl -eq 1 ]; then sed 's#^/\.github/ #/.gitlab/ #' "$ct" > "$ct.gl" && mv "$ct.gl" "$ct"; fi
    put root "$ct" "CODEOWNERS"; rm -f "$ct"
  else say "SKIP   CODEOWNERS (pass --owners @org/team)"; add_todo "create CODEOWNERS with human owners (never agent accounts); re-run with --owners"; fi
  # --- agent adapters (adapters/agent/*): kit files are hash-tracked in .sdlc/agents/, project files created only if absent
  if has_agent claude; then
    ak="$kit/adapters/agent/claude-code"
    put managed "$ak/guard.sh" ".sdlc/agents/claude-code/guard.sh" x
    put managed "$ak/spawn.sh" ".sdlc/agents/claude-code/spawn.sh" x
    put managed "$ak/audit.sh" ".sdlc/agents/claude-code/audit.sh" x
    put managed "$ak/settings.json" ".sdlc/agents/claude-code/settings.json"
    put managed "$ak/manifest.yml" ".sdlc/agents/claude-code/manifest.yml"
    put root "$ak/CLAUDE.md" "CLAUDE.md"
    if [ -e "$target/.claude/settings.json" ] && ! grep -q 'agents/claude-code/guard.sh' "$target/.claude/settings.json"; then
      add_todo "wire the Claude guard: merge hooks + deny rules from .sdlc/agents/claude-code/settings.json into .claude/settings.json (check fails until you do)"; fi
    if [ -e "$target/.claude/settings.json" ] && ! grep -q 'agents/claude-code/spawn.sh' "$target/.claude/settings.json"; then
      add_todo "wire the team spawn hook: merge the Agent|Task hook from .sdlc/agents/claude-code/settings.json into .claude/settings.json (check requires it once an agent team is installed)"; fi
    put root "$ak/settings.json" ".claude/settings.json"
    put root "$ak/skills/pr-ready/SKILL.md" ".claude/skills/pr-ready/SKILL.md"
    put root "$ak/skills/verify-tool/SKILL.md" ".claude/skills/verify-tool/SKILL.md"
    put root "$ak/skills/sdlc-tailor/SKILL.md" ".claude/skills/sdlc-tailor/SKILL.md"
    put root "$ak/agents/gate-reviewer.md" ".claude/agents/gate-reviewer.md"
    if [ "$team" != none ]; then
      for f in "$ak"/agents/*.md; do [ -f "$f" ] || continue; [ "$(basename "$f")" = gate-reviewer.md ] && continue; put root "$f" ".claude/agents/$(basename "$f")"; done
      if [ "$team" = full ]; then
        for f in "$ak"/agents/specialists/*.md; do [ -f "$f" ] || continue; put root "$f" ".claude/agents/$(basename "$f")"; done
      fi
    fi
  fi
  has_agent copilot && put root "$kit/adapters/agent/copilot/copilot-instructions.md" ".github/copilot-instructions.md"
  has_agent cursor && put root "$kit/adapters/agent/cursor/sdlc.mdc" ".cursor/rules/sdlc.mdc"
  [ -n "$agent" ] && add_todo "agent controls here are convenience; for org-wide enforcement of Claude Code hooks use managed settings (see docs/11-agent-adapters.md)"
  if [ "$team" != none ]; then
    grep -Eq '^[[:space:]]*/?\.agent-work/?[[:space:]]*$' "$target/.gitignore" 2>/dev/null || add_todo "ignore the agent blackboard: add '.agent-work/' to .gitignore (agents write working notes there)"
  fi

  # --- hooks
  if [ $nohooks -eq 1 ]; then say "SKIP   hooks (--no-hooks)"; add_todo "enable hooks: git config core.hooksPath .sdlc/hooks"
  else cur=$(git -C "$target" config core.hooksPath)
    if [ -z "$cur" ] || [ "$cur" = ".sdlc/hooks" ]; then
      [ "$cur" = ".sdlc/hooks" ] || { say "CONFIG core.hooksPath=.sdlc/hooks"; [ $dry -eq 1 ] || git -C "$target" config core.hooksPath .sdlc/hooks; }
    else say "SKIP   hooks (core.hooksPath already '$cur')"; add_todo "call .sdlc/hooks/* from your existing hooks ('$cur')"; fi
  fi
  # --- config + manifest
  if [ $dry -eq 0 ]; then
    mkdir -p "$target/.sdlc"
    sort -k2 "$newm" > "$manifest"
    printf 'version=%s\nprofile=%s\nplatform=%s\nagent=%s\nteam=%s\nstack=%s\n' "$(cat "$kit/VERSION")" "$profile" "$platform" "${agent:-none}" "$team" "${stack:-unknown}" > "$target/.sdlc/config"
    [ "$license" = none ] && echo "license=none" >> "$target/.sdlc/config"
  fi
  [ "$platform" = github ] && add_todo "review then apply rulesets as a human admin: sh .sdlc/adapters/github/apply.sh plan"
  [ "$platform" = gitlab ] && add_todo "review then apply the project settings as a human Maintainer: sh .sdlc/adapters/gitlab/apply.sh plan (docs/18: what each GitLab plan enforces)"
  [ -z "$noadapter" ] || add_todo "set branch protection and approvals on $noadapter by hand: no adapter exists yet"
  add_todo "fill in 'Project facts' in AGENTS.md; set break_glass_users/agent_accounts in .sdlc/policy/profiles.yml"
  echo "summary: created=$created updated=$updated kept=$kept skipped=$skipped"
  echo "next:$todo"
  exit 0
fi

if [ "$cmd" = check ]; then
  # Drift detection, not tamper-proofing: anyone who can edit the kit can edit MANIFEST. The control is CODEOWNERS review of .sdlc/ plus server-side rules.
  # Do not run on an untrusted checkout: gates are only executed when managed files are intact.
  fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
  nolink .sdlc/MANIFEST
  [ -f "$manifest" ] || { echo "FAIL not installed (no .sdlc/MANIFEST); run init"; exit 1; }
  mod=0
  for core in .sdlc/gates/run.sh .sdlc/hooks/commit-msg .sdlc/hooks/pre-commit .sdlc/hooks/pre-push .sdlc/policy/pr.rego; do
    grep -q "  $core\$" "$manifest" || { bad "MANIFEST lacks core entry $core (truncated or edited)"; mod=1; }
  done
  while read -r h f; do
    [ -L "$target/$f" ] && { bad "$f is a symlink"; mod=1; continue; }
    [ -f "$target/$f" ] || { bad "missing $f"; mod=1; continue; }
    [ "$(hash "$target/$f")" = "$h" ] || { bad "modified $f (re-run init --force to restore, via a reviewed PR)"; mod=1; }
  done < "$manifest"
  # an adapter left behind by a platform change is no longer hash-tracked, yet a human may run it with an admin token
  for f in "$target"/.sdlc/adapters/*/*; do
    [ -e "$f" ] || [ -L "$f" ] || continue; rel=${f#"$target"/}
    cut -c67- "$manifest" | grep -qxF -- "$rel" || { bad "$rel is not tracked (platform changed?); remove it or re-run init --platform"; mod=1; }
  done
  [ $mod -eq 0 ] && ok "managed files intact"
  [ "$(git -C "$target" config core.hooksPath)" = ".sdlc/hooks" ] && ok "hooks enabled" || bad "core.hooksPath is not .sdlc/hooks"
  [ -f "$target/AGENTS.md" ] && ok "AGENTS.md present" || bad "AGENTS.md missing"
  ag_cfg=$(sed -n 's/^agent=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  # config is user-editable: an installed claude guard (hash-tracked in MANIFEST) counts as configured even if agent= was changed
  grep -q '  \.sdlc/agents/claude-code/guard\.sh$' "$manifest" && case ",$ag_cfg," in *",claude,"*) ;; *) ag_cfg="${ag_cfg:+$ag_cfg,}claude"; echo "info claude guard is installed; checking it although .sdlc/config agent= omits it" ;; esac
  tm_cfg=$(sed -n 's/^team=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  tm=${tm_cfg:-none}
  tm_run=0; tm_has=0
  grep -q '  \.sdlc/team/roles\.yml$' "$manifest" && tm_has=1
  case "$tm" in core|full) tm_run=1 ;; *) if [ $tm_has -eq 1 ]; then tm=core; tm_run=1; echo "info agent team is installed; checking it although .sdlc/config team= omits it"; fi ;; esac
  if [ $tm_run -eq 1 ]; then
    tm_ok=1
    for f in roles.yml lanes.yml specialists.yml; do grep -q "  \.sdlc/team/$f\$" "$manifest" || { bad "team: MANIFEST lacks .sdlc/team/$f (re-run init)"; tm_ok=0; }; done
    [ $tm_ok -eq 1 ] && ok "team: .sdlc/team files tracked ($tm)"
  fi
  # non-destructive installer: a team dir left behind by a downgrade (init --team none) stays on disk, so flag it
  if [ $tm_has -eq 0 ] && [ -e "$target/.sdlc/team" ]; then bad "team: .sdlc/team/ exists but is not tracked (left over after --team none?); remove .sdlc/team/ or re-run init --team core"; fi
  case ",$ag_cfg," in *",claude,"*)
    cs="$target/.claude/settings.json"
    # structural heuristic (no JSON parser available): the guard must appear once per matcher, both matchers present, onFailure=block on each, no onFailure override
    if [ -f "$cs" ] && [ "$(grep -c 'agents/claude-code/guard\.sh' "$cs")" -ge 2 ] && [ "$(grep -Ec '"onFailure"[[:space:]]*:[[:space:]]*"block"' "$cs")" -ge 2 ] && ! grep -Eq '"onFailure"[[:space:]]*:[[:space:]]*"(continue|ignore|warn)"' "$cs" \
       && grep -Eq '"matcher"[[:space:]]*:[[:space:]]*"Bash"' "$cs" && grep -Eq '"matcher"[[:space:]]*:[[:space:]]*"Edit\|Write\|NotebookEdit' "$cs"; then ok "claude: guard hook wired (Bash + Edit|Write, onFailure=block)"
    else bad "claude: .claude/settings.json does not wire .sdlc/agents/claude-code/guard.sh for Bash and Edit|Write (merge from .sdlc/agents/claude-code/settings.json)"; fi
    # the team spawn hook matters only once an agent team is installed (docs/13)
    if [ -f "$target/.sdlc/team/roles.yml" ]; then
      if [ -f "$cs" ] && grep -q 'agents/claude-code/spawn\.sh' "$cs" && grep -Eq '"matcher"[[:space:]]*:[[:space:]]*"Agent\|Task"' "$cs" && [ "$(grep -Ec '"onFailure"[[:space:]]*:[[:space:]]*"block"' "$cs")" -ge 3 ]; then ok "claude: team spawn hook wired (Agent|Task, onFailure=block)"
      else bad "claude: agent team installed but .claude/settings.json does not wire .sdlc/agents/claude-code/spawn.sh for Agent|Task (merge from .sdlc/agents/claude-code/settings.json)"; fi
    fi
    grep -qs '@AGENTS.md' "$target/CLAUDE.md" && ok "claude: CLAUDE.md imports AGENTS.md" || bad "claude: CLAUDE.md must import @AGENTS.md"
    for sf in "$target"/.claude/settings*.json; do [ -f "$sf" ] && grep -Eqi '"disableAllHooks"[[:space:]]*:[[:space:]]*"?true' "$sf" && bad "claude: hooks disabled in $(basename "$sf")"; done ;;
  esac
  case ",$ag_cfg," in *",copilot,"*) grep -qs 'AGENTS.md' "$target/.github/copilot-instructions.md" && ok "copilot: instructions point to AGENTS.md" || bad "copilot: .github/copilot-instructions.md missing or does not mention AGENTS.md" ;; esac
  case ",$ag_cfg," in *",cursor,"*) grep -qs 'AGENTS.md' "$target/.cursor/rules/sdlc.mdc" && ok "cursor: rule points to AGENTS.md" || bad "cursor: .cursor/rules/sdlc.mdc missing or does not mention AGENTS.md" ;; esac
  rs="$target/.sdlc/release/allowed_signers"
  if [ -f "$rs" ]; then echo "info release signers: $(awk 'NF && $1 !~ /^#/' "$rs" | wc -l | tr -d ' ') configured in .sdlc/release/allowed_signers (trust anchor; changes need a code owner)"; fi
  case ",$ag_cfg," in *",claude,"*) if grep -q 'agents/claude-code/audit\.sh' "$target/.claude/settings.json" 2>/dev/null; then echo "info agent audit hook: wired"; else echo "info agent audit hook: not wired (optional; see docs/12-release-audit.md)"; fi ;; esac
  echo "info team: $tm"
  [ -n "$ag_cfg" ] && [ "$ag_cfg" != none ] && echo "info agents: $ag_cfg (user-level settings or flags can still disable hooks; use managed settings for org enforcement)"
  # the installed adapter decides whose CODEOWNERS rules apply
  gl=0; pfn=github; grep -q ' \.sdlc/adapters/gitlab/' "$manifest" 2>/dev/null && { gl=1; pfn=gitlab; }
  co=""; for c in $(co_files $pfn); do [ -f "$target/$c" ] && { co="$target/$c"; break; }; done
  if [ -n "$co" ]; then
    ok "CODEOWNERS present"
    [ $gl -eq 0 ] || echo "info CODEOWNERS read as GitLab does: ${co#"$target"/}; only rules before the first [section] count, and no '!' exclusion there"
    covers "$co" $gl && ok "CODEOWNERS covers .sdlc/ (last matching rule has an owner)" || bad "CODEOWNERS does not give .sdlc/ an owner (last matching rule wins; add at the end: /.sdlc/ @owner)"
    pfa="$target/.sdlc/policy/profiles.yml"
    agline=$(sed -n 's/^  agent_accounts:[[:space:]]*//p' "$pfa" 2>/dev/null | sed 's/[[:space:]]*#.*$//' | head -1)
    case "$agline" in
      "[]") ;;
      "["*"]") set -f; for a in $(printf '%s' "$agline" | tr -d '[]' | tr ',' ' ' | tr -d '\042\047'); do
                 a=${a#@}; valid "$a" '^[A-Za-z0-9._-]+(\[bot\])?$' || { bad "agent account name not checkable: $a"; continue; }
                 has_owner "$co" "@$a" && bad "agent account $a is a code owner"
               done; set +f ;;
      *) [ -f "$pfa" ] && bad "agent_accounts is not a one-line list like [a, b]; cannot verify agents are not code owners" ;;
    esac
  else bad "CODEOWNERS missing"; fi
  # security-relevant settings that are not hash-tracked: show them so a reviewer sees them on every check
  pf="$target/.sdlc/policy/profiles.yml"
  grep -q '^license=none$' "$target/.sdlc/config" 2>/dev/null && echo "info license gate DISABLED (license=none in .sdlc/config)"
  echo "info settings: profile=$(sed -n 's/^  profile: *//p' "$pf" 2>/dev/null | head -1) break_glass_users=$(sed -n 's/^  break_glass_users: *//p' "$pf" 2>/dev/null | sed 's/[[:space:]]*#.*$//' | head -1) agent_accounts=$(sed -n 's/^  agent_accounts: *//p' "$pf" 2>/dev/null | sed 's/[[:space:]]*#.*$//' | head -1)"
  if [ $mod -eq 0 ]; then
    if (cd "$target" && sh .sdlc/gates/run.sh >/dev/null 2>&1); then ok "gates pass"; else bad "gates fail (run: sh .sdlc/gates/run.sh)"; fi
  else bad "gates not run: managed files modified (restore first; never run kit code you do not trust)"; fi
  [ $fail -eq 0 ] && echo "sdlc check: OK" || echo "sdlc check: FAILED"
  exit $fail
fi
die "usage: sdlc.sh init|check [options]"

#!/bin/sh
# SDLC kit installer (Linux, Git Bash). Needs only sh, git, and sha256sum (or shasum).
# Usage: sh installer/sdlc.sh init|check [--target DIR] [--profile team|small|solo] [--platform github|none]
#          [--agent claude] [--owners @org/team] [--license none] [--dry-run] [--force] [--no-hooks]
# init is non-destructive: your files are never overwritten; kit files in .sdlc/ are updated only if you have not modified them.
kit=$(cd "$(dirname "$0")/.." && pwd)
die() { echo "sdlc: $*" >&2; exit 1; }
nl='
'
valid() { case "$1" in *"$nl"*) return 1 ;; esac; printf '%s' "$1" | grep -Eq "$2"; }
# CODEOWNERS is last-match-wins: the last rule that matches .sdlc/ must have an owner
covers() { awk '!/^[[:space:]]*#/ && NF { p=$1; if (p=="*"||p=="/.sdlc/"||p=="/.sdlc"||p==".sdlc/"||p==".sdlc"||p=="/.sdlc/**"||p==".sdlc/**") { seen=1; last=($2 ~ /^@/) ? 1 : 0 } } END { exit !(seen && last) }' "$1"; }
has_owner() { awk -v a="$2" '!/^[[:space:]]*#/ { for (i=2;i<=NF;i++) if (tolower($i)==tolower(a)) f=1 } END { exit !f }' "$1"; }
need() { [ $# -ge 2 ] || die "missing value for $1"; }

cmd=$1; [ -n "$cmd" ] && shift
target=.; profile=""; platform=""; agent=""; owners=""; license=""; dry=0; force=0; nohooks=0
while [ $# -gt 0 ]; do
  case "$1" in
    --target) need "$@"; target=$2; shift 2 ;;
    --profile) need "$@"; profile=$2; shift 2 ;;
    --platform) need "$@"; platform=$2; shift 2 ;;
    --agent) need "$@"; agent=$2; shift 2 ;;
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
  _p=$target; _ifs=$IFS; IFS=/; set -f
  for _c in $1; do _p="$_p/$_c"; if [ -L "$_p" ]; then IFS=$_ifs; set -- "$_p"; die "refusing: $1 is a symlink"; fi; done
  IFS=$_ifs; set +f; return 0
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
      else say "SKIP   $rel (exists; template in .sdlc/templates/)"; skipped=$((skipped+1)); fi ;;
  esac
}

if [ "$cmd" = init ]; then
  # --- detect
  if [ -z "$platform" ]; then
    case "$(git -C "$target" remote get-url origin 2>/dev/null)" in *github.com*) platform=github ;; *) platform=none ;; esac
  fi
  case "$platform" in github|none) ;; *) die "unsupported platform: $platform" ;; esac
  [ "$platform" = none ] || [ -d "$kit/adapters/platform/$platform" ] || die "no adapter for $platform"
  if [ -z "$profile" ]; then profile=$(awk '/^defaults:/{d=1} d&&/profile:/{print $2; exit}' "$kit/core/policy/profiles.yml"); fi
  valid "$profile" '^(team|small|solo)$' || die "profile must be team, small or solo"
  [ -z "$owners" ] || valid "$owners" '^@[A-Za-z0-9._/-]+$' || die "--owners must look like @org/team or @user"
  [ -z "$license" ] || valid "$license" '^none$' || die "--license only accepts 'none' (opt out of the LICENSE gate)"
  [ -n "$license" ] || license=$(sed -n 's/^license=//p' "$target/.sdlc/config" 2>/dev/null | head -1)
  [ -z "$agent" ] || valid "$agent" '^claude$' || die "unsupported --agent (supported: claude)"
  stack=""
  for m in package.json:node pyproject.toml:python requirements.txt:python go.mod:go pom.xml:java build.gradle:java Cargo.toml:rust; do
    [ -e "$target/${m%%:*}" ] && case ",$stack," in *",${m##*:},"*) ;; *) stack="$stack${stack:+,}${m##*:}" ;; esac
  done
  ls "$target"/*.csproj "$target"/*.sln >/dev/null 2>&1 && stack="$stack${stack:+,}dotnet"
  echo "sdlc init: target=$target platform=$platform profile=$profile stack=${stack:-unknown} agent=${agent:-none}"

  for g in .sdlc .sdlc/MANIFEST .sdlc/config .sdlc/.gitignore .sdlc/.gitattributes AGENTS.md CLAUDE.md CODEOWNERS .github .github/CODEOWNERS docs/CODEOWNERS .github/PULL_REQUEST_TEMPLATE.md .github/ISSUE_TEMPLATE .github/ISSUE_TEMPLATE/task.md .github/ISSUE_TEMPLATE/break-glass.md; do nolink "$g"; done
  # --- managed kit files (.sdlc/)
  for f in "$kit"/core/gates/*.sh; do put managed "$f" ".sdlc/gates/$(basename "$f")" x; done
  for f in commit-msg pre-commit pre-push; do put managed "$kit/core/hooks/$f" ".sdlc/hooks/$f" x; done
  for f in gates.yml pr.rego pr_test.rego; do put managed "$kit/core/policy/$f" ".sdlc/policy/$f"; done
  if [ "$platform" != none ]; then
    for f in "$kit"/adapters/platform/$platform/*; do
      case "$f" in *.sh) put managed "$f" ".sdlc/adapters/$platform/$(basename "$f")" x ;; *) put managed "$f" ".sdlc/adapters/$platform/$(basename "$f")" ;; esac
    done
  fi
  put managed "$kit/VERSION" ".sdlc/VERSION"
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
  put root "$kit/core/templates/.github/PULL_REQUEST_TEMPLATE.md" ".github/PULL_REQUEST_TEMPLATE.md"
  put root "$kit/core/templates/.github/ISSUE_TEMPLATE/task.md" ".github/ISSUE_TEMPLATE/task.md"
  put root "$kit/core/templates/.github/ISSUE_TEMPLATE/break-glass.md" ".github/ISSUE_TEMPLATE/break-glass.md"
  if [ -e "$target/CODEOWNERS" ] || [ -e "$target/.github/CODEOWNERS" ] || [ -e "$target/docs/CODEOWNERS" ]; then say "SKIP   CODEOWNERS (exists)"; skipped=$((skipped+1))
    for c in CODEOWNERS .github/CODEOWNERS docs/CODEOWNERS; do [ -f "$target/$c" ] && { covers "$target/$c" || add_todo "add '/.sdlc/ @owner' to $c so kit changes need an owner's review"; break; }; done
  elif [ -n "$owners" ]; then
    ct=$(mktemp) && sed "s#@REPLACE-ME/maintainers#$owners#" "$kit/core/templates/CODEOWNERS" | grep -v '^# Replace' > "$ct"; put root "$ct" "CODEOWNERS"; rm -f "$ct"
  else say "SKIP   CODEOWNERS (pass --owners @org/team)"; add_todo "create CODEOWNERS with human owners (never agent accounts); re-run with --owners"; fi
  if [ "$agent" = claude ]; then ct=$(mktemp) && printf '@AGENTS.md\n' > "$ct"; put root "$ct" "CLAUDE.md"; rm -f "$ct"; fi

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
    printf 'version=%s\nprofile=%s\nplatform=%s\nagent=%s\nstack=%s\n' "$(cat "$kit/VERSION")" "$profile" "$platform" "${agent:-none}" "${stack:-unknown}" > "$target/.sdlc/config"
    [ "$license" = none ] && echo "license=none" >> "$target/.sdlc/config"
  fi
  [ "$platform" = github ] && add_todo "review then apply rulesets as a human admin: sh .sdlc/adapters/github/apply.sh plan"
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
  [ $mod -eq 0 ] && ok "managed files intact"
  [ "$(git -C "$target" config core.hooksPath)" = ".sdlc/hooks" ] && ok "hooks enabled" || bad "core.hooksPath is not .sdlc/hooks"
  [ -f "$target/AGENTS.md" ] && ok "AGENTS.md present" || bad "AGENTS.md missing"
  co=""; for c in CODEOWNERS .github/CODEOWNERS docs/CODEOWNERS; do [ -f "$target/$c" ] && { co="$target/$c"; break; }; done
  if [ -n "$co" ]; then
    ok "CODEOWNERS present"
    covers "$co" && ok "CODEOWNERS covers .sdlc/ (last matching rule has an owner)" || bad "CODEOWNERS does not give .sdlc/ an owner (last matching rule wins; add at the end: /.sdlc/ @owner)"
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

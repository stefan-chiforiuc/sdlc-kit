#!/bin/sh
# End-of-phase harness. Run: sh tests/run-all.sh   (OPA=/path/to/opa if not on PATH)
root=$(cd "$(dirname "$0")/.." && pwd); cd "$root"; fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# 1 hooks
sh tests/hooks.sh >/dev/null && ok "hook tests" || bad "hook tests"
# 1b gates
sh tests/gates.sh >/dev/null && ok "gate tests" || bad "gate tests"
sh core/gates/run.sh >/dev/null 2>&1 && ok "gates pass on this repo" || bad "gates pass on this repo"
sh tests/github-adapter.sh >/dev/null && ok "github adapter tests" || bad "github adapter tests"
# adapter contract: every adapter manifest must satisfy every core gate (anchored, non-vacuous)
gl=$(grep -- '- id:' core/policy/gates.yml | awk '{print $3}'); con=0
[ -n "$gl" ] || { bad "no gates found in gates.yml"; con=1; }
for m in adapters/platform/*/manifest.yml; do
  for gid in $gl; do grep -Eq "^  - $gid( |$)" "$m" || { bad "$m missing gate $gid"; con=1; }; done
done
[ $con -eq 0 ] && ok "adapter contract"
sh tests/installer.sh >/dev/null && ok "installer tests (sh)" || bad "installer tests (sh)"
# installer surface: sdlc.ps1 must mention the same flags and output tokens as sdlc.sh (behaviour is tested by tests/installer.ps1, which runs on Windows only)
par=0
for t in --target --profile --platform --agent --team --owners --license --dry-run --force --no-hooks init check 'COPY   ' 'UPDATE ' 'KEEP   ' 'SKIP   ' 'summary: created=' 'sdlc check: OK' 'modified ' 'core.hooksPath'; do
  grep -qF -- "$t" installer/sdlc.sh && grep -qF -- "$t" installer/sdlc.ps1 || { bad "installer parity: '$t'"; par=1; }
done
[ -f tests/installer.ps1 ] || { bad "tests/installer.ps1 missing"; par=1; }
[ $par -eq 0 ] && ok "installer surface check (sh/ps1 share flags and tokens; substring match only)"
sh tests/agent-claude.sh >/dev/null && ok "claude-code adapter tests" || bad "claude-code adapter tests"
command -v ssh-keygen >/dev/null 2>&1 && ok "ssh-keygen available" || bad "ssh-keygen (OpenSSH) not found: release tests cannot run"
sh tests/release.sh >/dev/null 2>&1 && ok "release tests" || bad "release tests"
sh tests/audit.sh >/dev/null 2>&1 && ok "audit tests" || bad "audit tests"
# agent adapter contract: every agent manifest declares every control with a valid status; enforced/partial need an existing test that names the control
ac=0; cl=$(grep -- '- id:' core/policy/agent-controls.yml | awk '{print $3}')
[ -n "$cl" ] || { bad "no controls in agent-controls.yml"; ac=1; }
for m in adapters/agent/*/manifest.yml; do
  for cid in $cl; do
    st=$(sed -n "s/^  - $cid: *\([a-z]*\).*/\1/p" "$m" | head -1)
    case "$st" in enforced|partial|advisory|unsupported) ;; *) bad "$m: control $cid missing or invalid status"; ac=1 ;; esac
    case "$st" in enforced|partial)
      vb=$(sed -n 's/^verified_by: *\([^ #]*\).*/\1/p' "$m" | head -1)
      [ -f "$vb" ] || { bad "$m: $cid is $st without an existing verified_by test"; ac=1; continue; }
      grep -q "control: $cid" "$vb" || { bad "$m: $vb does not mention 'control: $cid'"; ac=1; } ;;
    esac
  done
  # every adapter must be reachable via the installer's --agent list (claude-code is exposed as 'claude')
  an=$(basename "$(dirname "$m")"); [ "$an" = claude-code ] && an=claude
  grep -q "$an" installer/sdlc.sh && grep -q "$an" installer/sdlc.ps1 || { bad "adapter $an is not wired into installer sh/ps1"; ac=1; }
done
[ $ac -eq 0 ] && ok "agent adapter contract"
# agent team (ADR 0011): roles, lanes and specialists are consistent
sh tests/team.sh >/dev/null && ok "agent team definitions" || bad "agent team definitions"
sh tests/toil.sh >/dev/null && ok "toil scripts" || bad "toil scripts"
# dogfood: this repo's Claude guard is the adapter's guard (single source of truth)
cmp -s adapters/agent/claude-code/guard.sh .claude/hooks/guard.sh && ok "repo guard == adapter guard" || bad "repo guard differs from adapters/agent/claude-code/guard.sh"
cmp -s adapters/agent/claude-code/spawn.sh .claude/hooks/spawn.sh && python3 -c '
import json; h=json.load(open(".claude/settings.json"))["hooks"]["PreToolUse"]
assert any(e.get("matcher")=="Agent|Task" and any("hooks/spawn.sh" in y["command"] and y.get("onFailure")=="block" for y in e["hooks"]) for e in h)' 2>/dev/null && ok "repo spawn hook == adapter, wired" || bad "repo spawn hook missing, differs from the adapter or not wired in .claude/settings.json"
da=0; for f in adapters/agent/claude-code/agents/*.md adapters/agent/claude-code/agents/specialists/*.md; do case "$f" in */specialists/*) [ -f "$f" ] || continue ;; esac; [ "$(basename "$f")" = gate-reviewer.md ] && continue; cmp -s "$f" ".claude/agents/$(basename "$f")" || { bad "repo agent differs from adapter: $(basename "$f")"; da=1; }; done; [ $da -eq 0 ] && ok "repo team and specialist agents == adapter agents"
# 2 shell syntax
syn=0; for f in core/hooks/* core/gates/*.sh core/release/*.sh adapters/platform/*/*.sh adapters/agent/*/*.sh installer/*.sh tools/*.sh tests/*.sh; do sh -n "$f" 2>/dev/null || { bad "syntax $f"; syn=1; }; done; [ $syn -eq 0 ] && ok "shell syntax"
# 3 policy tests (must run; a missing OPA is a failure, not a skip)
opa=${OPA:-$(command -v opa)}
if [ -z "$opa" ]; then bad "opa not found (set OPA=...)"
else
  "$opa" test core/policy >/dev/null 2>&1 && ok "policy tests" || bad "policy tests"
  n=$("$opa" eval -d core/policy -i core/examples/pr-denied.json -f raw 'count(data.sdlc.pr.deny)' 2>/dev/null)
  [ "$n" -gt 0 ] 2>/dev/null && ok "example denied" || bad "example denied"
  n=$("$opa" eval -d core/policy -i core/examples/pr-allowed.json -f raw 'count(data.sdlc.pr.deny)' 2>/dev/null)
  [ "$n" = 0 ] && ok "example allowed" || bad "example allowed"
fi
# 4 docs stay small (<= 80 lines) and ADRs short (<= 25)
for f in docs/*.md; do [ "$(wc -l < "$f")" -le 80 ] || bad "doc too long: $f"; done
for f in docs/adr/*.md; do [ "$(wc -l < "$f")" -le 25 ] || bad "ADR too long: $f"; done
ok "doc size"
# 5 templates present
for f in core/templates/AGENTS.md core/templates/CODEOWNERS core/templates/.github/PULL_REQUEST_TEMPLATE.md; do [ -f "$f" ] || bad "missing $f"; done; ok "templates"
# 5b README: every relative link must resolve
rl=0; for l in $(grep -o ']([^)]*)' README.md | sed 's/^](//; s/)$//' | grep -v -E '^(https?:|#)' | sed 's/#.*$//'); do [ -e "$l" ] || { bad "README links to missing path: $l"; rl=1; }; done; [ $rl -eq 0 ] && ok "README links resolve"
# 6 agents cannot be code owners (no 'bot'/'agent' handles in template)
grep -Eqi '@[a-z0-9_-]*(bot|agent)' core/templates/CODEOWNERS && bad "agent in CODEOWNERS" || ok "codeowners humans"
# 7 agent harness: settings valid JSON, guard blocks bad calls, skills/agents present
python3 -c 'import json;json.load(open(".claude/settings.json"))' 2>/dev/null && ok "claude settings json" || bad "claude settings json"
g=".claude/hooks/guard.sh"
printf '{"command":"git push origin main"}' | sh $g 2>/dev/null; [ $? -eq 2 ] && ok "guard blocks push main" || bad "guard blocks push main"
printf '{"command":"git commit --no-verify"}' | sh $g 2>/dev/null; [ $? -eq 2 ] && ok "guard blocks no-verify" || bad "guard blocks no-verify"
printf '{"command":"gh pr merge 1"}' | sh $g 2>/dev/null; [ $? -eq 2 ] && ok "guard blocks merge" || bad "guard blocks merge"
printf '{"command":"GITHUB_TOKEN=t sh adapters/platform/github/apply.sh apply --yes"}' | sh $g 2>/dev/null; [ $? -eq 2 ] && ok "guard blocks ruleset apply" || bad "guard blocks ruleset apply"
printf '{"command":"git push -u origin claude/x"}' | sh $g 2>/dev/null; [ $? -eq 0 ] && ok "guard allows branch push" || bad "guard allows branch push"
for f in .claude/skills/*/SKILL.md .claude/agents/*.md; do head -1 "$f" | grep -q '^---$' || bad "frontmatter $f"; done; ok "skills/agents"
[ -f AGENTS.md ] && [ -f CLAUDE.md ] && ok "agent instructions" || bad "agent instructions"
[ $fail -eq 0 ] && echo "HARNESS PASS" || echo "HARNESS FAIL"
exit $fail

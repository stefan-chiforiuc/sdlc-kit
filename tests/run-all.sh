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
# installer surface: sdlc.ps1 must mention the same flags and output tokens as sdlc.sh (ps1 itself is UNVERIFIED until run on Windows)
par=0
for t in --target --profile --platform --agent --owners --license --dry-run --force --no-hooks init check 'COPY   ' 'UPDATE ' 'KEEP   ' 'SKIP   ' 'summary: created=' 'sdlc check: OK' 'modified ' 'core.hooksPath'; do
  grep -qF -- "$t" installer/sdlc.sh && grep -qF -- "$t" installer/sdlc.ps1 || { bad "installer parity: '$t'"; par=1; }
done
[ -f tests/installer.ps1 ] || { bad "tests/installer.ps1 missing"; par=1; }
[ $par -eq 0 ] && ok "installer surface check (sh/ps1 share flags and tokens; substring match only)"
# 2 shell syntax
syn=0; for f in core/hooks/* core/gates/*.sh adapters/platform/*/*.sh installer/*.sh tools/*.sh tests/*.sh; do sh -n "$f" 2>/dev/null || { bad "syntax $f"; syn=1; }; done; [ $syn -eq 0 ] && ok "shell syntax"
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

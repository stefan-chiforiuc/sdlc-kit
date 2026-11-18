#!/bin/sh
# End-of-phase harness. Run: sh tests/run-all.sh   (OPA=/path/to/opa if not on PATH)
root=$(cd "$(dirname "$0")/.." && pwd); cd "$root"; fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# 1 hooks
sh tests/hooks.sh >/dev/null && ok "hook tests" || bad "hook tests"
# 2 shell syntax
for f in core/hooks/* tests/*.sh; do sh -n "$f" 2>/dev/null || bad "syntax $f"; done; ok "shell syntax"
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
[ $fail -eq 0 ] && echo "HARNESS PASS" || echo "HARNESS FAIL"
exit $fail

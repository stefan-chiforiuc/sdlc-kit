#!/bin/sh
# Consistency of core/team (ADR 0011) and its gate-related rules. Run: sh tests/team.sh
root=$(cd "$(dirname "$0")/.." && pwd); cd "$root" || exit 1
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
L=core/team/lanes.yml
ids() { sed -n 's/^  - id: *\([a-z0-9-]*\).*/\1/p' "$1"; }
roles=$(ids core/team/roles.yml); specs=$(ids core/team/specialists.yml)
[ -n "$roles" ] && [ -n "$specs" ] || { bad "no roles or specialists found"; exit 1; }
known=" $(echo $roles $specs) "
for r in orchestrator developer tester auditor gate-reviewer; do case "$known" in *" $r "*) ;; *) bad "required role missing: $r" ;; esac; done
dup=$(printf '%s\n' $roles $specs | sort | uniq -d); [ -z "$dup" ] && ok "role and specialist ids unique" || bad "duplicate ids: $dup"
line() { grep -E "^  - \{id: *$1," "$L"; }
field() { line "$1" | sed -n "s/.*$2: *\[\([^]]*\)\].*/\1/p" | tr ',+|?' '    '; }
has() { case " $(field "$1" "$2") " in *" $3 "*) return 0 ;; esac; return 1; }
lanes=$(sed -n 's/^  - {id: *\([a-z0-9-]*\),.*/\1/p' "$L")
[ "$(printf '%s\n' $lanes | wc -l)" -ge 10 ] && ok "lanes defined ($(printf '%s\n' $lanes | wc -l))" || bad "too few lanes"
# paths name known roles; budgets well-formed
lb=0
for l in $lanes; do
  line "$l" | grep -Eq 'budget: *\{agents: *[0-9]+, *parallel: *[0-9]+, *minutes: *[0-9]+, *calls: *[0-9]+\}' || { bad "lane $l: missing or malformed budget"; lb=1; }
  for x in $(field "$l" path); do case "$known" in *" $x "*) ;; *) bad "lane $l: unknown role '$x'"; lb=1 ;; esac; done
done
[ $lb -eq 0 ] && ok "lane paths name known roles; budgets well-formed"
rr=0; for t in $(sed -n 's/.*becomes: *\[\([^]]*\)\].*/\1/p' "$L" | tr ',' ' '); do
  case " $(echo $lanes) " in *" $t "*) ;; *) bad "re-route target is not a lane: $t"; rr=1 ;; esac
done; [ $rr -eq 0 ] && ok "re-route targets are lanes"
# consult edges: known roles or the word specialist; writing roles are never consulted
writers=$(awk '/^  - id:/{id=$3} /writes: true/{print id}' core/team/roles.yml)
ce=0
for c in $(sed -n 's/.*consults: *\[\([^]]*\)\].*/\1/p' core/team/roles.yml | tr ',' ' '); do
  [ "$c" = specialist ] && continue
  case "$known" in *" $c "*) ;; *) bad "consult target unknown: $c"; ce=1 ;; esac
  for w in $writers; do [ "$c" = "$w" ] && { bad "writing role consulted directly: $c"; ce=1; }; done
done
[ $ce -eq 0 ] && ok "consult edges valid; writing roles ($(echo $writers)) only started by the orchestrator"
# gate rules: ask-first lanes (AGENTS.md: deps, data migrations, infra/CI/permissions) stop for a human
g=0
for l in upgrade migration infra; do has "$l" human ask || { bad "lane $l must have human: ask"; g=1; }; done
# every lane with a writing role ends in a PR a human approves (review only comments; incident re-routes)
for l in $lanes; do
  case "$l" in review|incident) continue ;; esac
  for w in $writers; do has "$l" path "$w" && { has "$l" human pr || { bad "lane $l has writer $w but no human: pr"; g=1; }; break; }; done
done
line critical | grep -q 'preempts: true' || { bad "critical must preempt"; g=1; }
line critical | grep -Eiq 'skip|bypass|no-?gate' && { bad "critical must not carry a gate-skip field"; g=1; }
has infra path gate-reviewer || { bad "infra must include gate-reviewer"; g=1; }
has small path gate-reviewer || { bad "small must include gate-reviewer"; g=1; }
[ $g -eq 0 ] && ok "gate rules: ask-first lanes, PR for writers, critical preempts without skipping gates, infra reviewed"
# docs/14 table lists exactly the lanes in lanes.yml
doc=$(sed -n 's/^| \([a-z-]*\) | .*/\1/p' docs/14-agent-lanes.md | grep -v '^lane$' | sort | tr '\n' ' ')
dat=$(printf '%s\n' $lanes | sort | tr '\n' ' ')
[ "$doc" = "$dat" ] && ok "docs/14 lane table matches lanes.yml" || bad "docs/14 lanes [$doc] differ from lanes.yml [$dat]"
exit $fail

#!/bin/sh
# GitHub adapter. Usage: sh apply.sh plan|apply --yes|check
# Env: SDLC_REPO=owner/repo (default: origin), SDLC_PROFILE (default: profiles.yml), SDLC_REQUIRED_CHECKS="harness",
#      SDLC_BREAK_GLASS_TEAM_ID (digits), SDLC_AGENT_ACCOUNTS="bot1 bot2" or SDLC_NO_AGENTS=1, GITHUB_TOKEN (apply/check), SDLC_API (https).
# plan needs no token or network. apply needs Administration:write and is for a human admin, never an agent.
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../../.." && pwd)
. "$here/lib.sh"
# profiles: installed layout (.sdlc/policy) or kit layout (core/policy)
if [ -f "$here/../../policy/profiles.yml" ]; then prof_default="$here/../../policy/profiles.yml"; else prof_default="$root/core/policy/profiles.yml"; fi
prof_file=${SDLC_PROFILES:-$prof_default}

profile=${SDLC_PROFILE:-$(awk '/^defaults:/{d=1} d&&/profile:/{print $2; exit}' "$prof_file")}
valid "$profile" '^[a-z0-9_-]+$' || die "invalid profile"
pval() { awk -v p="$profile" -v k="$1" '$1==p":"{b=1;next} b&&/^  [a-z]/{b=0} b&&$1==k":"{print $2; exit}' "$prof_file"; }
approvals=$(pval min_human_approvals); selfok=$(pval author_may_approve)
valid "$approvals" '^[0-9]+$' || die "unknown profile '$profile'"
lastpush=true
if [ "$selfok" = true ]; then approvals=0; lastpush=false; note="NOTE: profile $profile lets the author approve; GitHub cannot, so approvals=0 (delay is policy-only)."; fi

req=${SDLC_REQUIRED_CHECKS:-harness}
valid "$req" '^[A-Za-z0-9._/ -]+$' || die "SDLC_REQUIRED_CHECKS has invalid characters"
checks=""; for c in $req; do checks="$checks${checks:+,}{\"context\":\"$c\"}"; done
bypass=""
if [ -n "$SDLC_BREAK_GLASS_TEAM_ID" ]; then
  valid "$SDLC_BREAK_GLASS_TEAM_ID" '^[0-9]+$' || die "SDLC_BREAK_GLASS_TEAM_ID must be digits"
  bypass="{\"actor_id\":$SDLC_BREAK_GLASS_TEAM_ID,\"actor_type\":\"Team\",\"bypass_mode\":\"pull_request\"}"
fi
# all substituted values are validated above, newlines rejected (digits, [A-Za-z0-9._/ -], fixed JSON), so sed delimiter '#' and '&' cannot occur
render() { sed -e "s#__APPROVALS__#$approvals#" -e "s#__LASTPUSH__#$lastpush#" -e "s#__CHECKS__#$checks#" -e "s#__BYPASS__#$bypass#" "$here/ruleset.tpl.json"; }
rid() { call GET "/repos/$repo/rulesets" | tr '{' '\n' | grep '"name":"sdlc-default-branch"' | sed -E 's/.*"id":([0-9]+).*/\1/' | head -1; }

case "$1" in
  plan)
    echo "# repo=$repo profile=$profile approvals=$approvals checks=$req"; [ -n "$note" ] && echo "# $note"
    echo "# would POST/PUT $api/repos/$repo/rulesets (needs Administration:write, run by a human admin)"; render ;;
  apply)
    [ "$2" = "--yes" ] || die "refusing without --yes (run 'plan' first and review)"; need_token
    id=$(rid); body=$(render)
    if [ -n "$id" ]; then call PUT "/repos/$repo/rulesets/$id" "$body" >/dev/null && echo "updated ruleset $id"
    else call POST "/repos/$repo/rulesets" "$body" >/dev/null && echo "created ruleset"; fi ;;
  check)
    need_token; fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
    id=$(rid); [ -n "$id" ] || { echo "FAIL ruleset sdlc-default-branch missing"; exit 1; }
    r=$(call GET "/repos/$repo/rulesets/$id" | tr -d ' \n') || { echo "FAIL cannot read ruleset"; exit 1; }
    has() { echo "$r" | grep -Eq "$1"; }
    pr=$(echo "$r" | sed 's/{"type":/\
{"type":/g' | grep '^{"type":"pull_request"')
    inpr() { echo "$pr" | grep -Eq "$1"; }
    has '"enforcement":"active"' && ok "enforcement active" || bad "enforcement active"
    has '"include":\["~DEFAULT_BRANCH"\],"exclude":\[\]' && ok "targets default branch, no excludes" || bad "targets default branch, no excludes"
    inpr "\"required_approving_review_count\":$approvals[,}]" && ok "approvals=$approvals" || bad "approvals=$approvals"
    inpr '"require_code_owner_review":true[,}]' && ok "code owner review" || bad "code owner review"
    inpr "\"require_last_push_approval\":$lastpush[,}]" && ok "last push approval=$lastpush" || bad "last push approval=$lastpush"
    inpr '"dismiss_stale_reviews_on_push":true[,}]' && ok "dismiss stale reviews" || bad "dismiss stale reviews"
    inpr '"required_review_thread_resolution":true[,}]' && ok "thread resolution" || bad "thread resolution"
    for t in deletion non_fast_forward required_linear_history required_status_checks; do has "\"type\":\"$t\"" && ok "rule $t" || bad "rule $t"; done
    has '"strict_required_status_checks_policy":true[,}]' && ok "strict status checks" || bad "strict status checks"
    for c in $req; do has "\"context\":\"$c\"" && ok "required check $c" || bad "required check $c"; done
    n=$(echo "$r" | grep -o '"actor_type"' | wc -l)
    if [ -n "$SDLC_BREAK_GLASS_TEAM_ID" ]; then
      [ "$n" -eq 1 ] && has "\"actor_id\":$SDLC_BREAK_GLASS_TEAM_ID[,}]" && has '"actor_type":"Team"' && has '"bypass_mode":"pull_request"' && ok "bypass = break-glass team (pull_request)" || bad "bypass is not exactly the break-glass team in pull_request mode"
    else has '"bypass_actors":\[\]' && ok "no bypass actors" || bad "bypass actors present or not visible (token may lack admin rights)"; fi
    if [ -z "$SDLC_AGENT_ACCOUNTS" ] && [ "$SDLC_NO_AGENTS" != 1 ]; then bad "set SDLC_AGENT_ACCOUNTS (or SDLC_NO_AGENTS=1): agent checks would be vacuous"; fi
    for u in $SDLC_AGENT_ACCOUNTS; do
      valid "$u" '^[A-Za-z0-9-]+$' || { bad "invalid agent account name"; continue; }
      p=$(call GET "/repos/$repo/collaborators/$u/permission" 2>/dev/null | tr -d ' \n')
      case "$p" in
        *'"permission":"admin"'*|*'"role_name":"admin"'*|*'"role_name":"maintain"'*) bad "agent $u has admin/maintain" ;;
        *'"permission":"'*) ok "agent $u not admin/maintain" ;;
        *) bad "agent $u: permission could not be verified" ;;
      esac
    done
    f=""; [ -f CODEOWNERS ] && f=CODEOWNERS; [ -z "$f" ] && [ -f .github/CODEOWNERS ] && f=.github/CODEOWNERS
    if [ -n "$f" ]; then
      co=0; for u in $SDLC_AGENT_ACCOUNTS; do grep -Eqi "@$u([[:space:]]|$)" "$f" && { bad "agent $u in CODEOWNERS"; co=1; }; done
      [ $co -eq 0 ] && ok "CODEOWNERS present, no agents"
    else bad "CODEOWNERS missing"; fi
    exit $fail ;;
  *) die "usage: apply.sh plan|apply --yes|check" ;;
esac

#!/bin/sh
# Offline tests for adapters/platform/github using a stub curl. Run: sh tests/github-adapter.sh
root=$(cd "$(dirname "$0")/.." && pwd); A="$root/adapters/platform/github/apply.sh"; AU="$root/adapters/platform/github/audit-issue.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; mkdir "$tmp/bin" "$tmp/stub"
for t in sh git grep sed awk tr head tail wc cat cp mv cut sort dirname mktemp rm chmod python3; do p=$(command -v $t) && ln -s "$p" "$tmp/bin/$t"; done
# stub curl: like `curl -f` - unknown GET paths fail (exit 22); logs request, argv and the header file content separately
cat > "$tmp/bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$STUB_DIR/argv"
m=GET; data=""; url=""; hdr=""
while [ $# -gt 0 ]; do case "$1" in -X) m=$2; shift 2;; -d) data=$2; shift 2;; -H) case "$2" in @*) hdr=${2#@};; esac; shift 2;; -*) shift;; *) url=$1; shift;; esac; done
printf "%s %s %s\n" "$m" "$url" "$data" >> "$STUB_DIR/log"
[ -n "$hdr" ] && cat "$hdr" >> "$STUB_DIR/hdr"
f="$STUB_DIR/${m}_$(echo "${url#https://api.github.com}" | tr '/' '_')"
[ -f "$STUB_DIR/FAIL_${m}_$(echo "${url#https://api.github.com}" | tr '/' '_')" ] && { echo "curl: (22) HTTP 500" >&2; exit 22; }
if [ -f "$f" ]; then cat "$f"; elif [ "$m" = GET ]; then echo "curl: (22) HTTP 404" >&2; exit 22; else echo '{}'; fi
STUB
chmod +x "$tmp/bin/curl"
export STUB_DIR="$tmp/stub" SDLC_REPO=o/r PATH="$tmp/bin"
plan() { sh "$A" plan; }
has() { echo "$1" | grep -q "$2"; }
RS="$STUB_DIR/GET__repos_o_r_rulesets_42"; LIST="$STUB_DIR/GET__repos_o_r_rulesets"
# realistic API-style ruleset: extra fields, id, source, extra parameters
real() { plan | grep -v '^#' | python3 -c '
import json,sys
d=json.load(sys.stdin); d["id"]=42; d["source_type"]="Repository"; d["created_at"]="2026-01-01T00:00:00Z"
for r in d["rules"]:
    if r["type"]=="pull_request": r["parameters"]["allowed_merge_methods"]=["squash","rebase"]
print(json.dumps(d,separators=(",",":")))'; }
setrs() { cat > "$RS"; }
checkfails() { sh "$A" check >/dev/null 2>&1; [ $? -ne 0 ]; }

# --- plan
for pf in team:2 small:1 solo:0; do n=${pf%%:*}; w=${pf##*:}
  out=$(SDLC_PROFILE=$n plan); has "$out" "\"required_approving_review_count\": $w" && ok "plan $n approvals=$w" || bad "plan $n approvals=$w"
  echo "$out" | grep -v '^#' | python3 -c 'import json,sys;json.load(sys.stdin)' 2>/dev/null && ok "plan $n valid JSON" || bad "plan $n valid JSON"
done
out=$(SDLC_PROFILE=solo plan); has "$out" "NOTE: profile solo" && ok "solo note shown" || bad "solo note shown"
out=$(SDLC_BREAK_GLASS_TEAM_ID=77 plan); has "$out" '"actor_id":77,"actor_type":"Team","bypass_mode":"pull_request"' && ok "break-glass team bypass" || bad "break-glass team bypass"
out=$(plan); has "$out" '"bypass_actors": \[\]' && ok "no bypass by default" || bad "no bypass by default"
[ ! -f "$STUB_DIR/log" ] && ok "plan makes no network calls" || bad "plan makes no network calls"

# --- input validation (injection / bad input)
SDLC_PROFILE=nope sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "unknown profile rejected" || bad "unknown profile rejected"
SDLC_BREAK_GLASS_TEAM_ID='1},{"actor_type":"OrganizationAdmin"' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "team id injection rejected" || bad "team id injection rejected"
SDLC_REQUIRED_CHECKS='a"b' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "checks quote rejected" || bad "checks quote rejected"
SDLC_REQUIRED_CHECKS='a&b#c' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "checks sed chars rejected" || bad "checks sed chars rejected"
SDLC_API=http://evil.example sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "non-https API rejected" || bad "non-https API rejected"
SDLC_REPO='o/r/../x' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "repo path traversal rejected" || bad "repo path traversal rejected"
SDLC_REPO='o/r x' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "repo with space rejected" || bad "repo with space rejected"

NL='
'
SDLC_REQUIRED_CHECKS="a${NL}\"},{\"x\":\"" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "checks newline injection rejected" || bad "checks newline injection rejected"
SDLC_REPO="o/r${NL}/../x" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "repo newline rejected" || bad "repo newline rejected"
SDLC_PROFILE="team${NL}x" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "profile newline rejected" || bad "profile newline rejected"
SDLC_BREAK_GLASS_TEAM_ID="7${NL}8" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "team id newline rejected" || bad "team id newline rejected"

# --- apply
sh "$A" apply >/dev/null 2>&1; [ $? -ne 0 ] && ok "apply needs --yes" || bad "apply needs --yes"
GITHUB_TOKEN= sh "$A" apply --yes >/dev/null 2>&1; [ $? -ne 0 ] && ok "apply needs token" || bad "apply needs token"
export GITHUB_TOKEN=tok-SECRET-123
: > "$STUB_DIR/log"; sh "$A" apply --yes >/dev/null 2>&1; grep -q '^POST https://api.github.com/repos/o/r/rulesets ' "$STUB_DIR/log" && ok "apply creates" || bad "apply creates"
grep -q 'tok-SECRET-123' "$STUB_DIR/argv" && bad "token leaked into argv" || ok "token not in argv"
grep -q 'Bearer tok-SECRET-123' "$STUB_DIR/hdr" && ok "token sent via header file" || bad "token sent via header file"
echo '[{"id":42,"name":"sdlc-default-branch","enforcement":"active"}]' > "$LIST"
: > "$STUB_DIR/log"; sh "$A" apply --yes >/dev/null 2>&1; grep -q '^PUT https://api.github.com/repos/o/r/rulesets/42 ' "$STUB_DIR/log" && ok "apply updates existing" || bad "apply updates existing"

# --- check
cd "$tmp" && printf '* @humans\n' > CODEOWNERS; export SDLC_NO_AGENTS=1 SDLC_NO_DEPLOY=1
real | setrs
sh "$A" check >/dev/null 2>&1 && ok "check passes realistic compliant response" || bad "check passes realistic compliant response"
SDLC_PROFILE=small sh "$A" check >/dev/null 2>&1; [ $? -ne 0 ] && ok "check fails wrong approvals" || bad "check fails wrong approvals"
real | sed 's/"required_approving_review_count":2/"required_approving_review_count":20/' | setrs
checkfails && ok "check fails approvals 20 vs 2 (no prefix match)" || bad "check fails approvals 20 vs 2"
SDLC_PROFILE=small real | sed 's/"required_approving_review_count":1/"required_approving_review_count":10/' | setrs
SDLC_PROFILE=small sh "$A" check >/dev/null 2>&1; [ $? -ne 0 ] && ok "check fails approvals 10 vs 1" || bad "check fails approvals 10 vs 1"
real | sed 's/"require_code_owner_review":true/"require_code_owner_review":false/' | setrs; checkfails && ok "check fails no code owner review" || bad "check fails no code owner review"
real | sed 's/"~DEFAULT_BRANCH"/"refs\/heads\/other"/' | setrs; checkfails && ok "check fails wrong branch target" || bad "check fails wrong branch target"
real | sed 's/"exclude":\[\]/"exclude":["refs\/heads\/x"]/' | setrs; checkfails && ok "check fails when branches excluded" || bad "check fails when branches excluded"
real | sed 's/{"context":"harness"}//' | setrs; checkfails && ok "check fails missing required check" || bad "check fails missing required check"
real | sed 's/"strict_required_status_checks_policy":true/"strict_required_status_checks_policy":false/' | setrs; checkfails && ok "check fails non-strict checks" || bad "check fails non-strict checks"
real | sed 's/"dismiss_stale_reviews_on_push":true/"dismiss_stale_reviews_on_push":false/' | setrs; checkfails && ok "check fails no stale dismissal" || bad "check fails no stale dismissal"
real | sed 's/"enforcement":"active"/"enforcement":"disabled"/' | setrs; checkfails && ok "check fails disabled" || bad "check fails disabled"
real | sed 's/"bypass_actors":\[\]/"bypass_actors":[{"actor_id":1,"actor_type":"OrganizationAdmin","bypass_mode":"always"}]/' | setrs; checkfails && ok "check fails extra bypass" || bad "check fails extra bypass"
real | sed 's/"bypass_actors":\[\],//' | setrs; checkfails && ok "check fails bypass_actors not visible" || bad "check fails bypass_actors not visible"
# break-glass team configured
SDLC_BREAK_GLASS_TEAM_ID=77 real | setrs
SDLC_BREAK_GLASS_TEAM_ID=77 sh "$A" check >/dev/null 2>&1 && ok "check passes break-glass team only" || bad "check passes break-glass team only"
SDLC_BREAK_GLASS_TEAM_ID=77 real | sed 's/"bypass_mode":"pull_request"/"bypass_mode":"always"/' | setrs
SDLC_BREAK_GLASS_TEAM_ID=77 sh "$A" check >/dev/null 2>&1; [ $? -ne 0 ] && ok "check fails break-glass mode always" || bad "check fails break-glass mode always"
SDLC_BREAK_GLASS_TEAM_ID=77 real | sed 's/"bypass_actors":\[{/"bypass_actors":[{"actor_id":9,"actor_type":"OrganizationAdmin","bypass_mode":"always"},{/' | setrs
SDLC_BREAK_GLASS_TEAM_ID=77 sh "$A" check >/dev/null 2>&1; [ $? -ne 0 ] && ok "check fails extra actor beside break-glass team" || bad "check fails extra actor beside break-glass team"
real | setrs
# agents
unset SDLC_NO_AGENTS
checkfails && ok "check fails when agent list empty (not vacuous)" || bad "check fails when agent list empty"
export SDLC_AGENT_ACCOUNTS=bot
checkfails && ok "check fails when agent permission unverifiable (API error)" || bad "check fails when agent permission unverifiable"
echo '{"permission":"admin","role_name":"admin"}' > "$STUB_DIR/GET__repos_o_r_collaborators_bot_permission"; checkfails && ok "check fails agent admin" || bad "check fails agent admin"
echo '{"permission":"write","role_name":"maintain"}' > "$STUB_DIR/GET__repos_o_r_collaborators_bot_permission"; checkfails && ok "check fails agent maintain" || bad "check fails agent maintain"
echo '{"permission":"write","role_name":"write"}' > "$STUB_DIR/GET__repos_o_r_collaborators_bot_permission"
sh "$A" check >/dev/null 2>&1 && ok "check passes agent write" || bad "check passes agent write"
printf '* @bot\n' > CODEOWNERS; checkfails && ok "check fails agent in CODEOWNERS" || bad "check fails agent in CODEOWNERS"
printf '* @bottle\n' > CODEOWNERS; sh "$A" check >/dev/null 2>&1 && ok "CODEOWNERS similar name not a false hit" || bad "CODEOWNERS similar name not a false hit"
rm CODEOWNERS; checkfails && ok "check fails no CODEOWNERS" || bad "check fails no CODEOWNERS"
printf '* @humans\n' > CODEOWNERS; echo '[]' > "$LIST"; checkfails && ok "check fails missing ruleset" || bad "check fails missing ruleset"
echo '[{"id":42,"name":"sdlc-default-branch"}]' > "$LIST"; rm "$RS"; checkfails && ok "check fails when ruleset unreadable" || bad "check fails when ruleset unreadable"

# --- deployment environments (ADR 0010)
export SDLC_NO_AGENTS=1; unset SDLC_NO_DEPLOY SDLC_AGENT_ACCOUNTS
ENVRS="$STUB_DIR/GET__repos_o_r_environments_production"
envplan() { SDLC_ENVIRONMENTS="${ENVS:-production}" SDLC_ENV_REVIEWERS="${REVS:-User:123 Team:456}" "$@" sh "$A" plan; }
out=$(envplan); has "$out" '"wait_timer": 0' && has "$out" '"prevent_self_review": true' && has "$out" '{"type":"User","id":123},{"type":"Team","id":456}' && has "$out" '"protected_branches": true, "custom_branch_policies": false' && ok "plan: environment body for team (self-review blocked, no wait, protected branches only)" || bad "plan env team"
out=$(SDLC_PROFILE=solo envplan); has "$out" '"prevent_self_review": false' && has "$out" '"wait_timer": 1440' && has "$out" "NOTE: profile solo" && ok "plan: solo maps the cooling-off delay to wait_timer and allows self-review" || bad "plan env solo ($out)"
out=$(ENVS="production staging" envplan); [ "$(echo "$out" | grep -c 'would PUT .*environments/')" = 2 ] && ok "plan: one PUT per environment" || bad "plan env count"
for e in production staging; do SDLC_ENVIRONMENTS=$e SDLC_ENV_REVIEWERS="User:1" sh "$A" plan | sed -n '/^{$/,/^}$/p' | tail -6 | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; done
SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1" sh "$A" plan | awk '/environments\/production/{f=1} f' | sed '1d' | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["reviewers"]==[{"type":"User","id":1}]' 2>/dev/null && ok "plan: environment body is valid JSON" || bad "plan env JSON"
out=$(sh "$A" plan); has "$out" "no deployment environments configured" && ok "plan: says so when no environments are configured" || bad "plan no env"
SDLC_ENVIRONMENTS=production sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "environment without human reviewers refused" || bad "env without reviewers"
SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="octocat" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "reviewer must be User:<id> or Team:<id>" || bad "reviewer format"
SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1 User:2 User:3 User:4 User:5 User:6 User:7" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "more than 6 reviewers refused" || bad "7 reviewers"
for bad_env in 'prod/x' 'a;b' 'a b;c' '..' ; do SDLC_ENVIRONMENTS="$bad_env" SDLC_ENV_REVIEWERS="User:1" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "environment name rejected: $bad_env" || bad "env name: $bad_env"; done
SDLC_ENVIRONMENTS="production${NL}x" SDLC_ENV_REVIEWERS="User:1" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "environment name with newline rejected" || bad "env newline"
SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1${NL}User:2" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "reviewers with newline rejected" || bad "reviewers newline"
SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS='User:1},{"type":"User","id":2' sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "reviewer JSON injection rejected" || bad "reviewer injection"
# apply: one PUT per environment, with the rendered body
echo '[]' > "$LIST"; : > "$STUB_DIR/log"; SDLC_ENVIRONMENTS="production staging" SDLC_ENV_REVIEWERS="User:123" sh "$A" apply --yes >/dev/null 2>&1
flat=$(tr -d '\n' < "$STUB_DIR/log"); has "$flat" 'PUT https://api.github.com/repos/o/r/environments/production {.*"reviewers": \[{"type":"User","id":123}\]' && has "$flat" 'PUT https://api.github.com/repos/o/r/environments/staging {' && ok "apply: PUT for each environment with the reviewers" || bad "apply envs"
# check: realistic API responses
envresp() { # reviewers(JSON list, python) prevent wait branch -> compact JSON like the GitHub API (extra fields included)
  python3 -c '
import json,sys
revs=json.loads(sys.argv[1]); prevent=sys.argv[2]=="true"; wait=int(sys.argv[3]); branch=json.loads(sys.argv[4])
rules=[]
if wait: rules.append({"id":1,"node_id":"MDQ6R2F0ZTM3MzY=","type":"wait_timer","wait_timer":wait})
rr=[]
for r in revs:
    if r["type"]=="User": rr.append({"type":"User","reviewer":{"login":r["login"],"id":r["id"],"node_id":"MDQ6VXNlcjE=","avatar_url":"https://x/a.gif","type":"User","site_admin":False}})
    else: rr.append({"type":"Team","reviewer":{"id":r["id"],"node_id":"MDQ6VGVhbTE=","slug":"justice-league","name":"Justice League","privacy":"closed"}})
if revs: rules.append({"id":2,"node_id":"MDQ6R2F0ZTM3NTU=","prevent_self_review":prevent,"type":"required_reviewers","reviewers":rr})
rules.append({"id":3,"node_id":"MDQ6R2F0ZTM3NTY=","type":"branch_policy"})
print(json.dumps({"id":161088068,"node_id":"MDExOkVudmlyb25tZW50MTYxMDg4MDY4","name":"production","url":"https://api.github.com/x","created_at":"2020-11-23T22:00:40Z","protection_rules":rules,"deployment_branch_policy":branch},separators=(",",":")))' "$@"
}
GOODREV='[{"type":"User","login":"alice","id":123},{"type":"Team","id":456}]'; PB='{"protected_branches":true,"custom_branch_policies":false}'
printf '* @humans\n' > CODEOWNERS; echo '[{"id":42,"name":"sdlc-default-branch"}]' > "$LIST"; real | setrs
export SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:123 Team:456"
envresp "$GOODREV" true 0 "$PB" > "$ENVRS"; sh "$A" check >/dev/null 2>&1 && ok "check: compliant environment passes" || bad "check compliant env"
rm "$ENVRS"; checkfails && ok "check: missing or unreadable environment fails" || bad "check env missing"
envresp "$GOODREV" true 0 "$PB" > "$ENVRS"
envresp '[]' true 0 "$PB" > "$ENVRS"; checkfails && ok "check: environment without a required-reviewers rule fails" || bad "check no reviewers rule"
envresp '[{"type":"User","login":"alice","id":123}]' true 0 "$PB" > "$ENVRS"; checkfails && ok "check: a missing configured reviewer fails" || bad "check missing reviewer"
envresp '[{"type":"User","login":"alice","id":123},{"type":"Team","id":456},{"type":"User","login":"mallory","id":777}]' true 0 "$PB" > "$ENVRS"; checkfails && ok "check: an extra, unconfigured reviewer fails" || bad "check extra reviewer"
SDLC_AGENT_ACCOUNTS=bot SDLC_NO_AGENTS= SDLC_ENV_REVIEWERS="User:123 User:999" envresp '[{"type":"User","login":"alice","id":123},{"type":"User","login":"bot","id":999}]' true 0 "$PB" > "$ENVRS"
echo '{"permission":"write","role_name":"write"}' > "$STUB_DIR/GET__repos_o_r_collaborators_bot_permission"
SDLC_AGENT_ACCOUNTS=bot SDLC_ENV_REVIEWERS="User:123 User:999" sh "$A" check 2>&1 | grep -q "reviewer bot is a configured agent account" && ok "check: an agent account as environment reviewer fails" || bad "agent reviewer"
envresp "$GOODREV" false 0 "$PB" > "$ENVRS"; checkfails && ok "check: prevent_self_review=false fails for the team profile" || bad "self review"
SDLC_PROFILE=solo SDLC_ENV_REVIEWERS="User:123 Team:456" envresp "$GOODREV" false 60 "$PB" > "$ENVRS"; SDLC_PROFILE=solo sh "$A" check 2>&1 | grep -q "wait_timer 60 min is below 1440" && ok "check: solo needs the full cooling-off wait_timer" || bad "solo wait below"
envresp "$GOODREV" false 1440 "$PB" > "$ENVRS"; SDLC_PROFILE=solo sh "$A" check 2>&1 | grep -q "wait_timer 1440 min (>= 1440)" && ok "check: solo with the right wait_timer passes that rule" || bad "solo wait ok"
envresp "$GOODREV" true 0 'null' > "$ENVRS"; checkfails && ok "check: deployments allowed from any branch (policy null) fail" || bad "branch policy null"
envresp "$GOODREV" true 0 '{"protected_branches":false,"custom_branch_policies":true}' > "$ENVRS"; checkfails && ok "check: custom branch policies instead of protected branches fail" || bad "branch policy custom"
envresp '[{"type":"User","login":"alice","id":123},{"type":"Team","id":456}]' true 0 "$PB" | sed 's/{"type":"User","reviewer":{"login":"alice","id":123/{"type":"User","reviewer":{"id":123,"login":"alice"/' > "$ENVRS"; sh "$A" check >/dev/null 2>&1 && ok "check: reviewer key order (id before login) does not matter" || bad "key order"
envresp "$GOODREV" true 0 "$PB" > "$ENVRS"; unset SDLC_ENVIRONMENTS SDLC_ENV_REVIEWERS; checkfails && ok "check: no environments and no SDLC_NO_DEPLOY fails (not vacuous)" || bad "deploy vacuous"
SDLC_NO_DEPLOY=1 sh "$A" check >/dev/null 2>&1 && ok "check: SDLC_NO_DEPLOY=1 explicitly opts out" || bad "no deploy opt out"
# review findings: any number of agent accounts, case-insensitive, apply failure exit codes, id format, solo delay
export SDLC_ENVIRONMENTS=production
envresp '[{"type":"User","login":"alice","id":123},{"type":"User","login":"bot2","id":999}]' true 0 "$PB" > "$ENVRS"
for agents in "bot2" "bot1 bot2" "bot2 bot3 bot1" "Bot2" "BOT1 BOT2"; do
  SDLC_NO_AGENTS= SDLC_AGENT_ACCOUNTS="$agents" SDLC_ENV_REVIEWERS="User:123 User:999" sh "$A" check 2>&1 | grep -q "reviewer bot2 is a configured agent account" && ok "agent reviewer detected with accounts: $agents" || bad "agent reviewer with accounts: $agents"
done
SDLC_NO_AGENTS= SDLC_AGENT_ACCOUNTS="bot1 carol" SDLC_ENV_REVIEWERS="User:123 User:999" sh "$A" check 2>&1 | grep -q "is a configured agent account" && bad "agent flagged although no account matches" || ok "no agent reviewer flagged when no account matches"
echo '[]' > "$LIST"; : > "$STUB_DIR/FAIL_POST__repos_o_r_rulesets"; : > "$STUB_DIR/log"
o=$(SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1" sh "$A" apply --yes 2>&1); rc=$?
[ $rc -ne 0 ] && has "$o" "could not create ruleset" && ! grep -q 'environments' "$STUB_DIR/log" && ok "apply: a failed ruleset call exits non-zero and applies nothing else" || bad "apply ruleset failure with environments ($rc)"
o=$(SDLC_ENVIRONMENTS= sh "$A" apply --yes 2>&1); [ $? -ne 0 ] && ok "apply: a failed ruleset call exits non-zero without environments too" || bad "apply ruleset failure without environments"
rm "$STUB_DIR/FAIL_POST__repos_o_r_rulesets"; : > "$STUB_DIR/FAIL_PUT__repos_o_r_environments_production"
o=$(SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1" sh "$A" apply --yes 2>&1); rc=$?
[ $rc -ne 0 ] && has "$o" "created ruleset" && has "$o" "the ruleset WAS applied" && ok "apply: a failed environment call exits non-zero and says the ruleset was applied" || bad "apply environment failure ($rc)"
rm "$STUB_DIR/FAIL_PUT__repos_o_r_environments_production"
for badid in 'User:09' 'User:0' 'Team:-1' 'User:1234567890123456' 'User:1 Team:007'; do SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="$badid" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "reviewer id rejected: $badid" || bad "reviewer id: $badid"; done
sed 's/cooling_off_hours: 24/cooling_off_hours: x/' "$root/core/policy/profiles.yml" > "$tmp/prof_badhours.yml"
SDLC_PROFILES="$tmp/prof_badhours.yml" SDLC_PROFILE=solo SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="User:1" sh "$A" plan >/dev/null 2>&1; [ $? -ne 0 ] && ok "solo with a non-numeric cooling_off_hours and environments is refused" || bad "solo bad hours"
SDLC_ENVIRONMENTS= SDLC_PROFILES="$tmp/prof_badhours.yml" SDLC_PROFILE=solo sh "$A" plan >/dev/null 2>&1 && ok "solo plan without environments is unaffected by cooling_off_hours" || bad "solo no env"
unset SDLC_ENVIRONMENTS SDLC_ENV_REVIEWERS
export SDLC_NO_DEPLOY=1; unset SDLC_PROFILE

# --- audit issue
: > "$STUB_DIR/log"; printf 'break-glass by alice: "outage" \\ now\n' | sh "$AU" 7 >/dev/null 2>&1
grep -q '^POST https://api.github.com/repos/o/r/issues ' "$STUB_DIR/log" && grep -q 'PR #7' "$STUB_DIR/log" && grep -q 'break-glass' "$STUB_DIR/log" && ok "audit issue posted" || bad "audit issue posted"
tail -1 "$STUB_DIR/log" | sed 's/^POST [^ ]* //' | python3 -c 'import json,sys;json.load(sys.stdin)' 2>/dev/null && ok "audit body is valid JSON (escaped)" || bad "audit body is valid JSON (escaped)"
printf 'x\n' | sh "$AU" '7;rm' >/dev/null 2>&1; [ $? -ne 0 ] && ok "audit pr number validated" || bad "audit pr number validated"
exit $fail

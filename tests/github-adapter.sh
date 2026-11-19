#!/bin/sh
# Offline tests for adapters/platform/github using a stub curl. Run: sh tests/github-adapter.sh
root=$(cd "$(dirname "$0")/.." && pwd); A="$root/adapters/platform/github/apply.sh"; AU="$root/adapters/platform/github/audit-issue.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; mkdir "$tmp/bin" "$tmp/stub"
for t in sh git grep sed awk tr head tail wc cat cp mv dirname mktemp rm chmod python3; do p=$(command -v $t) && ln -s "$p" "$tmp/bin/$t"; done
# stub curl: like `curl -f` - unknown GET paths fail (exit 22); logs request, argv and the header file content separately
cat > "$tmp/bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$STUB_DIR/argv"
m=GET; data=""; url=""; hdr=""
while [ $# -gt 0 ]; do case "$1" in -X) m=$2; shift 2;; -d) data=$2; shift 2;; -H) case "$2" in @*) hdr=${2#@};; esac; shift 2;; -*) shift;; *) url=$1; shift;; esac; done
printf "%s %s %s\n" "$m" "$url" "$data" >> "$STUB_DIR/log"
[ -n "$hdr" ] && cat "$hdr" >> "$STUB_DIR/hdr"
f="$STUB_DIR/${m}_$(echo "${url#https://api.github.com}" | tr '/' '_')"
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
cd "$tmp" && printf '* @humans\n' > CODEOWNERS; export SDLC_NO_AGENTS=1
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

# --- audit issue
: > "$STUB_DIR/log"; printf 'break-glass by alice: "outage" \\ now\n' | sh "$AU" 7 >/dev/null 2>&1
grep -q '^POST https://api.github.com/repos/o/r/issues ' "$STUB_DIR/log" && grep -q 'PR #7' "$STUB_DIR/log" && grep -q 'break-glass' "$STUB_DIR/log" && ok "audit issue posted" || bad "audit issue posted"
tail -1 "$STUB_DIR/log" | sed 's/^POST [^ ]* //' | python3 -c 'import json,sys;json.load(sys.stdin)' 2>/dev/null && ok "audit body is valid JSON (escaped)" || bad "audit body is valid JSON (escaped)"
printf 'x\n' | sh "$AU" '7;rm' >/dev/null 2>&1; [ $? -ne 0 ] && ok "audit pr number validated" || bad "audit pr number validated"
exit $fail

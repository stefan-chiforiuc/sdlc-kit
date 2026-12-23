#!/bin/sh
# Offline tests for adapters/platform/gitlab using a stub curl. No token, no live GitLab. Run: sh tests/gitlab-adapter.sh
root=$(cd "$(dirname "$0")/.." && pwd); A="$root/adapters/platform/gitlab/apply.sh"; AU="$root/adapters/platform/gitlab/audit-issue.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; mkdir "$tmp/bin" "$tmp/stub" "$tmp/repo" "$tmp/tmpdir"
# Stub curl: HTTP errors are not curl failures (exit 0, status printed, body in the -o file). Fixture = $STUB_DIR/<METHOD>_<path>, "/" -> "_",
# the project prefix -> P. Page N>1 of a list = fixture + ".N", else []. Unknown GET -> 404. fails: "key|code|message"; neterr: "key" -> exit 6;
# emptycode: "key" -> no status. Logs request, argv and the header file separately.
cat > "$tmp/bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$STUB_DIR/argv"
m=GET; data=""; url=""; hdr=""; out=""
while [ $# -gt 0 ]; do case "$1" in -X) m=$2; shift 2;; -d) data=$2; shift 2;; -H) case "$2" in @*) hdr=${2#@};; esac; shift 2;; -o) out=$2; shift 2;; -w) shift 2;; -*) shift;; *) url=$1; shift;; esac; done
p=${url#https://gitlab.com/api/v4}; pg=1
case "$p" in *per_page=100\&page=*) pg=${p##*page=}; p=${p%%\?*} ;; *\?*) p=${p%%\?*} ;; esac
p=$(printf '%s' "$p" | sed 's#^/projects/g%2Fs%2Fp#P#; s#^/##' | tr '/' '_'); key="${m}_$p"; f="$STUB_DIR/$key"
[ "$m" = GET ] || printf '%s %s %s\n' "$m" "$p" "$data" >> "$STUB_DIR/writes"
printf '%s %s\n' "$m" "$url" >> "$STUB_DIR/log"
[ -n "$hdr" ] && cat "$hdr" >> "$STUB_DIR/hdr"
[ -f "$STUB_DIR/neterr" ] && grep -qx "$key" "$STUB_DIR/neterr" && { echo "curl: (6) Could not resolve host" >&2; exit 6; }
[ -f "$STUB_DIR/emptycode" ] && grep -qx "$key" "$STUB_DIR/emptycode" && { printf '{}' > "$out"; exit 0; }
code=200; fl=""; [ -f "$STUB_DIR/fails" ] && fl=$(grep -m1 "^$key|" "$STUB_DIR/fails")
if [ -n "$fl" ]; then c=${fl#*|}; code=${c%%|*}; printf '{"message":"%s"}' "${c#*|}" > "$out"
elif [ "$pg" -gt 1 ]; then if [ -f "$f.$pg" ]; then cat "$f.$pg" > "$out"; else printf '[]' > "$out"; fi
elif [ -f "$f" ]; then cat "$f" > "$out"
elif [ "$m" = GET ]; then code=404; printf '{"message":"404 Not Found"}' > "$out"
else printf '{}' > "$out"; fi
printf '%s' "$code"
STUB
chmod +x "$tmp/bin/curl"
export STUB_DIR="$tmp/stub" TMPDIR="$tmp/tmpdir" SDLC_REPO=g/s/p SDLC_PROFILE=team PATH="$tmp/bin:$PATH"
unset SDLC_API SDLC_GITLAB_TIER SDLC_ACK_UNSUPPORTED SDLC_NO_DEPLOY SDLC_NO_AGENTS SDLC_REQUIRED_CHECKS GITLAB_TOKEN
cd "$tmp/repo" || exit 1; mkdir -p docs .gitlab .github
# files whose names match list prefixes such as [1-3]: every test below also proves that no entry disappears through file name expansion
for i in 0 1 2 3 4 5 6 7 8 9 - ; do : > "./$i"; done
APPR="Group:9 User:1"; REV="Group:8 User:1"
full() { env SDLC_APPROVERS="$APPR" SDLC_AGENT_ACCOUNTS=bot1 SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS="$REV" SDLC_ACK_UNSUPPORTED=deploy-human-approval "$@"; }
free() { env SDLC_AGENT_ACCOUNTS=bot1 SDLC_NO_DEPLOY=1 SDLC_ACK_UNSUPPORTED=deploy-human-approval "$@"; }
# run EXPECTED_RC LABEL REGEX CMD...: exit code and a line of the output must both match (REGEX - : no text check)
run() {
  want=$1; label=$2; re=$3; shift 3
  out=$("$@" 2>&1); rc=$?
  if [ $rc -eq "$want" ] && { [ "$re" = - ] || printf '%s\n' "$out" | grep -Eq -- "$re"; }; then ok "$label"; else bad "$label (exit $rc)"; printf '%s\n' "$out" | grep -v '^ok ' | head -8; fi
}
writes() { [ ! -f "$STUB_DIR/writes" ] || cat "$STUB_DIR/writes"; }
nowrites() { [ -z "$(writes)" ] && ok "$1: no change sent" || { bad "$1: no change sent"; writes; }; }
sent() { writes | grep -qxF -- "$2" && ok "$1" || { bad "$1"; writes; }; }
sentjson() { writes | python3 -c '
import json,sys
n=0
for l in sys.stdin:
    json.loads(l.rstrip("\n").split(" ",2)[2]); n+=1
sys.exit(0 if n else 1)' 2>/dev/null && ok "$1: every request body is valid JSON" || bad "$1: every request body is valid JSON"; }

LV='"access_level_description":"x","deploy_key_id":null,"user_id":null,"group_id":null,"member_role_id":null'
PRJ='{"id":7,"default_branch":"main","namespace":{"id":5,"kind":"group"},"merge_method":"ff","only_allow_merge_if_pipeline_succeeds":true,"allow_merge_on_skipped_pipeline":false,"only_allow_merge_if_all_discussions_are_resolved":true,"allow_pipeline_trigger_approve_deployment":false}'
# good TIER: a project exactly as the policy wants it
good() {
  for x in "$STUB_DIR"/*; do [ ! -f "$x" ] || rm -f "$x"; done
  printf '%s' "$PRJ" > "$STUB_DIR/GET_P"
  printf '{"id":5,"kind":"group","plan":"%s"}' "$1" > "$STUB_DIR/GET_namespaces_5"
  co=true; [ "$1" != free ] || co=false
  printf '%s' "[{\"id\":1,\"name\":\"main\",\"push_access_levels\":[{\"id\":11,\"access_level\":0,$LV}],\"merge_access_levels\":[{\"id\":12,\"access_level\":40,$LV}],\"unprotect_access_levels\":[{\"id\":15,\"access_level\":40,$LV}],\"allow_force_push\":false,\"code_owner_approval_required\":$co,\"inherited\":false},{\"id\":2,\"name\":\"release/*\",\"push_access_levels\":[{\"id\":13,\"access_level\":30,$LV}],\"merge_access_levels\":[{\"id\":14,\"access_level\":30,$LV}],\"allow_force_push\":true,\"code_owner_approval_required\":false}]" > "$STUB_DIR/GET_P_protected_branches"
  echo '{"id":99,"status":"success","ref":"main"}' > "$STUB_DIR/GET_P_pipelines_latest"
  echo '[{"id":1,"name":"build","allow_failure":true},{"id":2,"name":"harness","status":"success","allow_failure":false,"pipeline":{"id":99}}]' > "$STUB_DIR/GET_P_pipelines_99_jobs"
  echo '[{"id":1,"username":"ann","access_level":50},{"id":2,"username":"bob","access_level":40,"member_role":null}]' > "$STUB_DIR/GET_P_members_all"
  echo '[{"id":66,"username":"Bot1","access_level":30,"member_role":null}]' > "$STUB_DIR/GET_P_members_all.2"
  [ "$1" != free ] || return 0
  echo '[{"id":3,"name":"Other","rule_type":"any_approver","approvals_required":0,"users":[],"groups":[],"eligible_approvers":[]},{"id":4,"name":"sdlc-human-approval","rule_type":"regular","approvals_required":2,"eligible_approvers":[{"id":1,"username":"ann","state":"active"},{"id":2,"username":"bob","state":"active"},{"id":3,"username":"cyd","state":"active"}],"users":[{"id":1,"username":"ann"}],"groups":[{"id":9,"name":"humans"}],"contains_hidden_groups":false,"applies_to_all_protected_branches":true}]' > "$STUB_DIR/GET_P_approval_rules"
  echo '{"allow_author_approval":{"value":false,"locked":false},"allow_committer_approval":{"value":false,"locked":false},"allow_overrides_to_approver_list_per_merge_request":{"value":false},"retain_approvals_on_push":{"value":false},"selective_code_owner_removals":{"value":false}}' > "$STUB_DIR/GET_P_merge_request_approval_setting"
  echo '[]' > "$STUB_DIR/GET_P_audit_events"
  echo '[{"name":"production","deploy_access_levels":[{"id":21,"access_level":40,"user_id":null,"group_id":null},{"id":22,"access_level":null,"user_id":1,"group_id":null},{"id":23,"access_level":null,"user_id":null,"group_id":8}],"approval_rules":[{"id":31,"user_id":1,"group_id":null,"access_level":null,"required_approvals":1},{"id":32,"user_id":null,"group_id":8,"access_level":null,"required_approvals":1}]}]' > "$STUB_DIR/GET_P_protected_environments"
  echo '[{"id":3,"username":"cyd","access_level":30}]' > "$STUB_DIR/GET_groups_8_members_all"
}
printf '* @g/humans\n/.sdlc/ @g/humans\n' > .gitlab/CODEOWNERS

# --- plan
good premium
for pf in team:2 small:1 solo:1; do n=${pf%%:*}; run 0 "plan $n approvals=${pf##*:}" "\"approvals_required\":${pf##*:}," full SDLC_PROFILE=$n sh "$A" plan; done
printf '%s\n' "$out" | grep '^{' | python3 -c 'import json,sys;[json.loads(l) for l in sys.stdin]' && ok "plan: valid JSON" || bad "plan: valid JSON"
run 0 "plan solo: self-approval on, note shown" 'NOTE: profile solo' full SDLC_PROFILE=solo sh "$A" plan
printf '%s' "$out" | grep -q '"allow_author_approval":true,"allow_committer_approval":true' && ok "plan solo: author may approve" || bad "plan solo: author may approve"
run 0 "plan names the unsupported gate" '^# UNSUPPORTED .*deploy-human-approval' sh "$A" plan
run 0 "plan without approvers says so" 'SDLC_APPROVERS is not set' sh "$A" plan
run 0 "plan free" '"allow_force_push":false}$' env SDLC_GITLAB_TIER=free sh "$A" plan
printf '%s' "$out" | grep -q 'approval_rules' && bad "plan free: no Premium calls" || ok "plan free: no Premium calls"
[ ! -f "$STUB_DIR/log" ] && ok "plan makes no network calls" || bad "plan makes no network calls"

# --- input validation
NL='
'
rej() { l=$1; shift; run 1 "rejected: $l" - env "$@" sh "$A" plan; }
rej "unknown profile" SDLC_PROFILE=nope
rej "profile newline" "SDLC_PROFILE=team${NL}x"
rej "http API" SDLC_API=http://gitlab.com/api/v4
rej "API with credentials" SDLC_API=https://u:p@gitlab.com/api/v4
rej "repo without group" SDLC_REPO=p
rej "repo traversal" SDLC_REPO=g/../p
rej "repo space" "SDLC_REPO=g/p x"
rej "repo query" "SDLC_REPO=g/p?x=1"
rej "repo encoded" SDLC_REPO=g%2Fp
rej "repo newline" "SDLC_REPO=g/p${NL}/../x"
rej "checks quote" 'SDLC_REQUIRED_CHECKS=a"b'
rej "checks newline" "SDLC_REQUIRED_CHECKS=a${NL}b"
rej "approver name" SDLC_APPROVERS=User:ann
rej "approver injection" 'SDLC_APPROVERS=User:1],"x":[1'
rej "approver newline" "SDLC_APPROVERS=Group:1${NL}User:2"
rej "environment without reviewers" SDLC_ENVIRONMENTS=production
rej "environment injection" 'SDLC_ENVIRONMENTS=a"b' SDLC_ENV_REVIEWERS=User:1
rej "environment dots" SDLC_ENVIRONMENTS=.. SDLC_ENV_REVIEWERS=User:1
rej "tier name" SDLC_GITLAB_TIER=gold
rej "agent list" 'SDLC_AGENT_ACCOUNTS=a;b'
run 1 "too few approvers (team, 2 users): auto-approval risk named" 'needs at least 3 approvers' env SDLC_APPROVERS="User:1 User:2" sh "$A" plan
run 1 "the same user twice is one approver" 'needs at least 3 approvers' env SDLC_APPROVERS="User:1 User:1 User:2" sh "$A" plan
run 0 "solo: one user is enough" - env SDLC_PROFILE=solo SDLC_APPROVERS=User:1 sh "$A" plan
# repo from origin: only a gitlab.com origin
git init -q . ; git remote add origin git@gitlab.com:g/s/q.git
run 0 "repo read from a gitlab.com ssh origin" 'repo=g/s/q ' env SDLC_REPO= sh "$A" plan
git remote remove origin; git remote add origin https://user@gitlab.com/g/s/q.git
run 0 "repo read from a gitlab.com https origin" 'repo=g/s/q ' env SDLC_REPO= sh "$A" plan
git remote remove origin; git remote add origin https://evil.example/gitlab.com/g/q.git
run 1 "another host's origin is not used" 'set SDLC_REPO' env SDLC_REPO= sh "$A" plan
[ ! -f "$STUB_DIR/log" ] && ok "rejected input makes no network calls" || bad "rejected input makes no network calls"

# --- token
run 1 "apply needs --yes" 'refusing without --yes' sh "$A" apply
run 1 "apply needs a token" 'GITLAB_TOKEN required' full sh "$A" apply --yes
run 1 "token with a newline is refused" 'GITLAB_TOKEN required' full GITLAB_TOKEN="a${NL}X-Evil: 1" sh "$A" apply --yes
export GITLAB_TOKEN=tok-SECRET-123
nowrites "refused apply"

# --- check: a compliant project
run 0 "check passes (premium)" '^ok   human-approval: approvers are exactly Group:9 User:1' full sh "$A" check
printf '%s\n' "$out" | grep -q '^UNSUPPORTED (acknowledged) deploy-human-approval: ' && ok "acknowledged gate is still printed" || bad "acknowledged gate is still printed"
printf '%s\n' "$out" | grep -q '^ok .*deploy-human-approval' && bad "unsupported gate is never ok" || ok "unsupported gate is never ok"
printf '%s\n' "$out" | grep -q 'agent bot1 is below Maintainer (level 30)' && ok "agent found on page 2, name case ignored" || bad "agent found on page 2, name case ignored"
nowrites "check"
grep -q SECRET "$STUB_DIR/argv" && bad "token not in argv" || ok "token not in argv"
grep -qx 'PRIVATE-TOKEN: tok-SECRET-123' "$STUB_DIR/hdr" && ok "token sent in the header file" || bad "token sent in the header file"
printf '%s' "$out" | grep -q SECRET && bad "token not in output" || ok "token not in output"
[ -z "$(ls "$TMPDIR" 2>/dev/null)" ] 2>/dev/null; set -- "$TMPDIR"/*; [ ! -e "$1" ] && ok "temporary files removed" || bad "temporary files removed"
for p in premium_trial ultimate ultimate_trial; do good $p; run 0 "check passes ($p)" - full sh "$A" check; done
good premium; run 1 "unsupported gate fails without acknowledgement" '^FAIL UNSUPPORTED deploy-human-approval' full SDLC_ACK_UNSUPPORTED= sh "$A" check
run 1 "acknowledging a supported gate fails" "names 'human-approval'" full SDLC_ACK_UNSUPPORTED="deploy-human-approval human-approval" sh "$A" check
run 1 "a wildcard is not an acknowledgement" "^FAIL UNSUPPORTED deploy" full SDLC_ACK_UNSUPPORTED='*' sh "$A" check

# --- check: free plan
good free
run 3 "check free: only plan limits: exit 3" '^FAIL human-approval: PLAN LIMIT' free sh "$A" check
for g in code-owner-review break-glass-recorded; do printf '%s\n' "$out" | grep -q "^FAIL $g: PLAN LIMIT" && ok "free: $g named as not enforced" || bad "free: $g named as not enforced"; done
printf '%s\n' "$out" | grep -Eq '^ok +(human-approval|break-glass)' && bad "free: no plan-limited gate is ok" || ok "free: no plan-limited gate is ok"
grep -Eq 'approval|audit|environments' "$STUB_DIR/log" && bad "free: no Premium call made" || ok "free: no Premium call made"
run 3 "check free: environments are a plan limit" 'deploy approvals for production: PLAN LIMIT' free SDLC_ENVIRONMENTS=production SDLC_ENV_REVIEWERS=User:1 sh "$A" check
sed 's/"merge_method":"ff"/"merge_method":"merge"/' "$STUB_DIR/GET_P" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/GET_P"
run 1 "check free: real drift is exit 1, not 3" 'FAIL protected-branch: fast-forward' free sh "$A" check
good free; run 1 "check free: unacknowledged gate is exit 1" 'FAIL UNSUPPORTED' free SDLC_ACK_UNSUPPORTED= sh "$A" check

# --- plan detection is never guessed
undet() { run 1 "$1" 'cannot determine the GitLab plan' full sh "$A" check; }
good premium; echo '{"id":5}' > "$STUB_DIR/GET_namespaces_5"; undet "plan not visible: undetermined"
good gold; undet "unknown plan name: undetermined"
good premium; echo 'GET_namespaces_5|403|403 Forbidden' > "$STUB_DIR/fails"; undet "403 on the namespace: undetermined"
run 1 "undetermined plan: apply changes nothing" 'Nothing was changed' full sh "$A" apply --yes; nowrites "undetermined plan"
run 0 "SDLC_GITLAB_TIER settles it" 'tier=premium \(SDLC_GITLAB_TIER, not confirmed' full SDLC_GITLAB_TIER=premium sh "$A" check
good premium; run 1 "claiming free on a premium project stops" 'GitLab says the plan is premium' free SDLC_GITLAB_TIER=free sh "$A" check
good free; echo '{"id":5}' > "$STUB_DIR/GET_namespaces_5"; run 1 "a wrong claim that GitLab does not show fails on the first Premium read" 'cannot read the approval rules' full SDLC_GITLAB_TIER=premium sh "$A" check
good free; run 1 "claiming premium on a free project stops" 'GitLab says the plan is free' full SDLC_GITLAB_TIER=premium sh "$A" check

# --- check: each drift fails. drift LABEL FIXTURE SED REGEX
drift() {
  good premium; sed "$3" "$STUB_DIR/$2" > "$tmp/x"
  [ "$(cat "$tmp/x")" != "$(cat "$STUB_DIR/$2")" ] || { bad "drift '$1' did not change the fixture"; return; }
  cp "$tmp/x" "$STUB_DIR/$2"; run 1 "drift: $1" "^FAIL .*$4" full sh "$A" check
}
PB=GET_P_protected_branches; AR=GET_P_approval_rules; PE=GET_P_protected_environments; ST=GET_P_merge_request_approval_setting
drift "developers may push" $PB 's/"id":11,"access_level":0/"id":11,"access_level":30/' 'push directly'
drift "maintainers may push" $PB 's/"id":11,"access_level":0/"id":11,"access_level":40/' 'push directly'
drift "a user may push" $PB 's/"id":11,"access_level":0,"access_level_description":"x","deploy_key_id":null,"user_id":null/"id":11,"access_level":0,"deploy_key_id":null,"user_id":6/' 'push directly'
drift "a deploy key may push" $PB 's/"id":11,"access_level":0,"access_level_description":"x","deploy_key_id":null/"id":11,"access_level":0,"deploy_key_id":6/' 'push directly'
drift "no push level returned" $PB 's/"push_access_levels":\[{"id":11[^]]*\]/"push_access_levels":[]/' 'push directly'
drift "developers may merge" $PB 's/"id":12,"access_level":40/"id":12,"access_level":30/' 'others than Maintainers'
drift "a second merge entry for a user" $PB 's/"merge_access_levels":\[{"id":12/"merge_access_levels":[{"id":19,"access_level":40,"user_id":6},{"id":12/' 'others than Maintainers'
drift "force push on" $PB 's/"allow_force_push":false/"allow_force_push":true/' 'force push off'
drift "code owner approval off" $PB 's/"code_owner_approval_required":true/"code_owner_approval_required":false/' 'code-owner-review: not required'
drift "branch not protected" $PB 's/"name":"main"/"name":"develop"/' 'main is not protected'
drift "a permissive wildcard rule also matches" $PB 's#"name":"release/\*"#"name":"m*"#' "rule 'm\*' lets someone push"
drift "a lone star rule also matches" $PB 's#"name":"release/\*"#"name":"*"#' "rule '\*' lets someone push"
for n in 'mai?' '[m]ain' 'main]' '\\\\main'; do drift "a rule named $n does not protect main" $PB "s/\"name\":\"main\"/\"name\":\"$n\"/" 'main is not protected'; done
for d in Group 'Deploy key'; do for i in 11 12; do drift "a hidden $d in entry $i" $PB "s/\\(\"id\":$i,\"access_level\":[0-9]*,\"access_level_description\":\\)\"x\"/\\1\"$d\"/" 'cannot be read'; done; done
drift "developers may unprotect" $PB 's/"id":15,"access_level":40/"id":15,"access_level":30/' 'others than Maintainers unprotect'
drift "merge trains may be skipped" GET_P 's/"merge_method"/"merge_trains_enabled":true,"merge_trains_skip_train_allowed":true,"merge_method"/' 'merge trains'
drift "latest pipeline is for another branch" GET_P_pipelines_latest 's/"ref":"main"/"ref":"x"/' 'cannot read the latest pipeline'
drift "only code owner approvals removed on push" GET_P_merge_request_approval_setting 's/selective_code_owner_removals":{"value":false/selective_code_owner_removals":{"value":true/' 'not only code owners'
drift "a blocked user is no approver" GET_P_approval_rules 's/"cyd","state":"active"/"cyd","state":"blocked"/' '2 eligible approvers, 3 needed'
drift "a required job twice, once soft" GET_P_pipelines_99_jobs 's/"name":"build"/"name":"harness"/' "job 'harness' may fail"
good premium; echo '<html>login</html>' > "$STUB_DIR/GET_P_audit_events"; run 1 "audit events: a page that is not a list fails" 'FAIL break-glass-recorded' full sh "$A" check
good premium; sed 's/"unprotect_access_levels":\[[^]]*\],//' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"; run 0 "unprotect levels not shown: said, not ok" 'who may unprotect the branch; not verified' full sh "$A" check
good premium; sed 's/"id":12,"access_level":40/"id":12,"access_level":0/' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"; run 0 "a merge freeze is stricter: accepted" - full sh "$A" check
run 0 "a merge freeze is kept by apply" 'unchanged protected branch main' full sh "$A" apply --yes
drift "merge commits allowed" GET_P 's/"ff"/"merge"/' 'fast-forward'
drift "pipeline not required" GET_P 's/"only_allow_merge_if_pipeline_succeeds":true/"only_allow_merge_if_pipeline_succeeds":false/' 'pipeline must succeed'
drift "skipped pipeline counts" GET_P 's/"allow_merge_on_skipped_pipeline":false/"allow_merge_on_skipped_pipeline":true/' 'skipped pipeline'
drift "skipped setting null" GET_P 's/"allow_merge_on_skipped_pipeline":false/"allow_merge_on_skipped_pipeline":null/' 'skipped pipeline'
drift "discussions may stay open" GET_P 's/discussions_are_resolved":true/discussions_are_resolved":false/' 'discussions'
drift "required job may fail" GET_P_pipelines_99_jobs 's/"status":"success","allow_failure":false/"status":"success","allow_failure":true/' "job 'harness' may fail"
drift "required job absent" GET_P_pipelines_99_jobs 's/"harness"/"tests"/' "no job 'harness'"
drift "agent is Maintainer" GET_P_members_all.2 's/"access_level":30/"access_level":40/' 'agent bot1 is Maintainer'
drift "agent level unreadable" GET_P_members_all.2 's/"access_level":30/"access_level":null/' 'agent bot1 is Maintainer or Owner, or its level'
drift "agent has a custom role" GET_P_members_all.2 's/"member_role":null/"member_role":{"id":5,"name":"x"}/' 'custom role'
drift "agent not a member" GET_P_members_all.2 's/Bot1/other/' 'not among the visible members'
drift "one approval" $AR 's/"approvals_required":2/"approvals_required":1/' 'approvals=2'
drift "any member may approve" $AR 's/"rule_type":"regular"/"rule_type":"any_approver"/' 'only the named approvers'
drift "rule not for all branches" $AR 's/"applies_to_all_protected_branches":true/"applies_to_all_protected_branches":false/' 'applies to all'
drift "hidden group" $AR 's/"contains_hidden_groups":false/"contains_hidden_groups":true/' 'hidden approver group'
drift "extra approver" $AR 's/"users":\[{"id":1,/"users":[{"id":5},{"id":1,/' 'approvers differ'
drift "missing approver group" $AR 's/"groups":\[{"id":9,"name":"humans"}\]/"groups":[]/' 'approvers differ'
drift "too few eligible approvers" $AR 's/,{"id":3,"username":"cyd","state":"active"}//' '2 eligible approvers, 3 needed'
drift "agent is an eligible approver" $AR 's/"cyd"/"BOT1"/' 'agent BOT1 can approve'
drift "rule renamed" $AR 's/sdlc-human-approval/x/' 'found 0'
drift "rule twice" $AR 's/"name":"Other"/"name":"sdlc-human-approval"/' 'found 2'
drift "author may approve" $ST 's/"allow_author_approval":{"value":false/"allow_author_approval":{"value":true/' 'authors may approve'
drift "committer may approve" $ST 's/"allow_committer_approval":{"value":false/"allow_committer_approval":{"value":true/' 'committers may approve'
drift "rules editable per merge request" $ST 's/per_merge_request":{"value":false/per_merge_request":{"value":true/' 'per merge request'
drift "approvals kept on push" $ST 's/on_push":{"value":false/on_push":{"value":true/' 'push removes'
drift "environment not protected" $PE 's/"production"/"staging"/' 'production: not protected'
drift "environment: extra deploy approver" $PE 's/{"id":31,"user_id":1,/{"id":30,"user_id":6,"group_id":null,"access_level":null,"required_approvals":1},{"id":31,"user_id":1,/' 'production: approvers differ'
drift "environment: zero approvals" $PE 's/"group_id":8,"access_level":null,"required_approvals":1/"group_id":8,"access_level":null,"required_approvals":0/' 'production: approvers differ'
drift "environment: developers may deploy" $PE 's/"id":21,"access_level":40/"id":21,"access_level":30/' 'deploy access differs'
drift "pipeline starter may approve deploys" GET_P 's/approve_deployment":false/approve_deployment":true/' 'whoever starts'
drift "agent in a deploy reviewer group" GET_groups_8_members_all 's/cyd/bot1/' 'agent bot1 is a member of reviewer Group:8'
good premium; run 1 "drift: the agent itself is a deploy reviewer" 'reviewer User:66 is an agent' full SDLC_ENV_REVIEWERS=User:66 sh "$A" check

# --- check: what cannot be read is never ok
for k in "$PB:cannot list protected" "GET_P_pipelines_latest:cannot read the latest pipeline" "GET_P_pipelines_99_jobs:cannot read the latest pipeline" "GET_P_members_all:cannot list the project members" "$AR:cannot read the approval rules" "$ST:cannot read the approval settings" "GET_P_audit_events:cannot read the project's audit" "$PE:cannot read protected env" "GET_groups_8_members_all:cannot list the members" "GET_P:cannot read project"; do
  key=${k%%:*}; good premium; echo "$key|403|403 Forbidden" > "$STUB_DIR/fails"; run 1 "403 on $key fails" "FAIL .*${k#*:}" full sh "$A" check
done
for b in '<html>login</html>' '[{"id":1,"name":"main"' '' '{"message":"x"}'; do good premium; printf '%s' "$b" > "$STUB_DIR/$PB"; run 1 "unreadable list '$b' fails" 'cannot list protected' full sh "$A" check; done
good premium; echo "GET_P|301|moved" > "$STUB_DIR/fails"; run 1 "redirect fails" 'redirect' full sh "$A" check
good premium; echo GET_P > "$STUB_DIR/neterr"; run 1 "network error fails" 'network error' full sh "$A" check
good premium; echo GET_P > "$STUB_DIR/emptycode"; run 1 "empty HTTP status fails" 'no HTTP status' full sh "$A" check
good premium; run 1 "no agents configured fails" 'agent checks would be vacuous' full SDLC_AGENT_ACCOUNTS= sh "$A" check
run 0 "SDLC_NO_AGENTS=1 accepted" - full SDLC_AGENT_ACCOUNTS= SDLC_NO_AGENTS=1 sh "$A" check
run 1 "no environments configured fails" 'deploys: set SDLC_ENVIRONMENTS' full SDLC_ENVIRONMENTS= sh "$A" check
run 1 "no approvers configured fails" 'set SDLC_APPROVERS' full SDLC_APPROVERS= sh "$A" check

# --- check: CODEOWNERS as GitLab reads it
co() { printf '%s\n' "$2" > "$1"; }
co .gitlab/CODEOWNERS '* @g/humans @bot1'; run 1 "agent as code owner fails" 'agent bot1 in .gitlab/CODEOWNERS' full sh "$A" check
for l in '* @g/humans,@bot1' '[Sec]@Bot1' '[My docs][2] @bot1'; do co .gitlab/CODEOWNERS "$l"; run 1 "agent as code owner found in '$l'" 'agent bot1 in' full sh "$A" check; done
co .gitlab/CODEOWNERS '# * @g/humans'; run 1 "CODEOWNERS without an owner fails" 'names no owner' full sh "$A" check
co .gitlab/CODEOWNERS '* @@developer'; run 1 "Developer role as code owner fails" 'Developer role' full sh "$A" check
co .gitlab/CODEOWNERS '* @g/humans'; co docs/CODEOWNERS '* @BOT1'; run 1 "docs/ is read before .gitlab/" 'agent bot1 in docs/CODEOWNERS' full sh "$A" check
co CODEOWNERS '* @g/humans'; run 0 "the root file is read first" '^ok   CODEOWNERS present' full sh "$A" check
rm -f CODEOWNERS docs/CODEOWNERS .gitlab/CODEOWNERS; co .github/CODEOWNERS '* @g/humans'; run 1 ".github/CODEOWNERS does not count on GitLab" 'CODEOWNERS missing' full sh "$A" check
rm -f .github/CODEOWNERS; co CODEOWNERS '* @g/humans'

# --- apply: new project
MS='PUT P {"only_allow_merge_if_pipeline_succeeds":true,"allow_merge_on_skipped_pipeline":false,"only_allow_merge_if_all_discussions_are_resolved":true,"merge_method":"ff"}'
good premium; for x in $PB $AR $PE; do echo '[]' > "$STUB_DIR/$x"; done
run 0 "apply on a new premium project" "Run 'check' now" full sh "$A" apply --yes; sentjson "apply premium"
sent "creates the branch protection" 'POST P_protected_branches {"name":"main","push_access_level":0,"merge_access_level":40,"allow_force_push":false,"code_owner_approval_required":true}'
sent "sets the merge settings" "$MS"
sent "sets the approval settings" 'PUT P_merge_request_approval_setting {"allow_author_approval":false,"allow_committer_approval":false,"allow_overrides_to_approver_list_per_merge_request":false,"retain_approvals_on_push":false,"selective_code_owner_removals":false}'
sent "creates the approval rule" 'POST P_approval_rules {"rule_type":"regular","name":"sdlc-human-approval","approvals_required":2,"user_ids":[1],"group_ids":[9],"applies_to_all_protected_branches":true}'
sent "creates the environment" 'POST P_protected_environments {"name":"production","deploy_access_levels":[{"access_level":40},{"group_id":8},{"user_id":1}],"approval_rules":[{"group_id":8,"required_approvals":1},{"user_id":1,"required_approvals":1}]}'
sent "turns deployment self-approval off" 'PUT P {"allow_pipeline_trigger_approve_deployment":false}'
grep -q SECRET "$STUB_DIR/argv" && bad "apply: token not in argv" || ok "apply: token not in argv"
good free; echo '[]' > "$STUB_DIR/$PB"
run 3 "apply on free: applies what it can, exit 3" 'NOT enforced on this plan .*human-approval code-owner-review break-glass-recorded' free sh "$A" apply --yes
sent "free: branch protection without Premium fields" 'POST P_protected_branches {"name":"main","push_access_level":0,"merge_access_level":40,"allow_force_push":false}'
sent "free: merge settings" "$MS"
[ "$(writes | wc -l)" -eq 2 ] && ok "free: no other request" || bad "free: no other request"

# --- apply: existing settings
good premium; run 0 "apply again" 'unchanged protected branch main' full sh "$A" apply --yes
printf '%s\n' "$out" | grep -q 'unchanged environment production' && ok "apply again: environment unchanged" || bad "apply again: environment unchanged"
sent "existing approval rule is updated in place" 'PUT P_approval_rules_4 {"name":"sdlc-human-approval","approvals_required":2,"user_ids":[1],"group_ids":[9],"applies_to_all_protected_branches":true,"remove_hidden_groups":true}'
sed 's/"id":11,"access_level":0/"id":11,"access_level":40/; s/"id":12,"access_level":40/"id":12,"access_level":30/; s/"allow_force_push":false/"allow_force_push":true/; s/"code_owner_approval_required":true/"code_owner_approval_required":false/' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"
run 0 "apply repairs an existing branch rule" 'applied protected branch main' full sh "$A" apply --yes
sent "loose levels are removed in the same request" 'PATCH P_protected_branches_main {"allowed_to_push":[{"id":11,"_destroy":true},{"access_level":0}],"allowed_to_merge":[{"id":12,"_destroy":true},{"access_level":40}],"allow_force_push":false,"code_owner_approval_required":true}'
writes | grep -q '^DELETE' && bad "nothing is ever unprotected" || ok "nothing is ever unprotected"
good premium; sed 's/{"id":31,"user_id":1,/{"id":30,"user_id":6,"group_id":null,"access_level":null,"required_approvals":1},{"id":31,"user_id":1,/; s/"id":21,"access_level":40/"id":21,"access_level":30/; s/"group_id":8,"access_level":null,"required_approvals":1/"group_id":8,"access_level":null,"required_approvals":0/' "$STUB_DIR/$PE" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PE"
run 0 "apply repairs an environment" 'applied environment production' full sh "$A" apply --yes; sentjson "apply repair"
sent "environment: wrong entries replaced, right ones kept" 'PUT P_protected_environments_production {"deploy_access_levels":[{"id":21,"_destroy":true},{"access_level":40}],"approval_rules":[{"id":30,"_destroy":true},{"id":32,"_destroy":true},{"group_id":8,"required_approvals":1}]}'
good free; sed 's/"allow_force_push":false/"allow_force_push":true/' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"
run 3 "free: force push can be repaired" - free sh "$A" apply --yes; sent "free: only force push is patched" 'PATCH P_protected_branches_main {"allow_force_push":false}'
good premium; sed 's/"default_branch":"main"/"default_branch":"rel\/v1"/' "$STUB_DIR/GET_P" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/GET_P"; echo '[]' > "$STUB_DIR/$PB"
run 0 "a default branch with a slash" 'applied protected branch rel/v1' full sh "$A" apply --yes

# --- apply: refusals change nothing
refuse() { run 1 "$1" "$2.*Nothing was changed" full sh "$A" apply --yes; nowrites "$1"; }
good free; sed 's/"id":11,"access_level":0/"id":11,"access_level":40/' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"
run 1 "free: loose levels on an existing rule need a human" "Allowed to push and merge' = No one" free sh "$A" apply --yes; nowrites "free: loose levels"
good premium; sed 's#"name":"release/\*"#"name":"m*"#' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"; refuse "a more permissive wildcard rule" "rule 'm\*' also matches main"
good premium; sed 's/"id":11,"access_level":0/"id":11,"access_level":40/; s/"inherited":false/"inherited":true/' "$STUB_DIR/$PB" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$PB"; refuse "a permissive inherited rule" "rule 'main' also matches main"
good premium; run 1 "premium without approvers" 'SDLC_APPROVERS is required' full SDLC_APPROVERS= sh "$A" apply --yes; nowrites "premium without approvers"
good premium; sed 's/"name":"Other"/"name":"sdlc-human-approval"/' "$STUB_DIR/$AR" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$AR"; refuse "duplicate approval rule" 'more than one approval rule'
good premium; sed 's/"approvals_required":2/"approvals_required":3/' "$STUB_DIR/$AR" > "$tmp/x"; cp "$tmp/x" "$STUB_DIR/$AR"; run 1 "a stricter approval rule is not lowered" 'requires 3 approvals, more than' full sh "$A" apply --yes; nowrites "a stricter approval rule"
good premium; echo "$AR|403|403 Forbidden" > "$STUB_DIR/fails"; refuse "approval rules unreadable" 'cannot read the approval rules'
good premium; echo "$PE|403|403 Forbidden" > "$STUB_DIR/fails"; refuse "environments unreadable" 'cannot read protected environments'
good premium; echo "$PB|500|oops" > "$STUB_DIR/fails"; refuse "protected branches unreadable" 'cannot list protected branches'
# --- apply: a failure half way is reported with what is in place
good premium; echo 'PUT_P_merge_request_approval_setting|403|403 Forbidden' > "$STUB_DIR/fails"
run 1 "failure half way: names what was applied" 'could not set approval settings. Already applied: merge settings' full sh "$A" apply --yes
writes | grep -q approval_rules && bad "stops at the first failure" || ok "stops at the first failure"
good premium; echo 'PUT_P|400|bad' > "$STUB_DIR/fails"; run 1 "failed merge settings: exit 1" 'HTTP 400 .*bad' full sh "$A" apply --yes
good free; echo 'PUT_P|400|bad' > "$STUB_DIR/fails"; run 1 "free: a failure is exit 1, not 3" 'could not set merge settings' free sh "$A" apply --yes
good premium; run 1 "unknown command" 'usage' sh "$A" nope

# --- audit issue
good premium
printf 'by "x" \\ y\ttab\001\nsecond\n' | sh "$AU" 12 >/dev/null 2>&1 && ok "audit issue" || bad "audit issue"; sentjson "audit issue"
writes | grep -q '^POST P_issues {"title":"audit: MR !12 .*"labels":"break-glass"}$' && ok "audit issue: title and label" || bad "audit issue: title and label"
: > "$STUB_DIR/writes"; printf 'x\n/close\n' | sh "$AU" 12 >/dev/null 2>&1; writes | grep -qF '\n> x\n> /close\n' && ok "audit issue: text cannot start a line (quick actions)" || bad "audit issue: quick action at line start"
: > "$STUB_DIR/writes"; sh "$AU" 12 </dev/null >/dev/null 2>&1 && ok "audit issue: empty input is fine" || bad "audit issue: empty input is fine"; nowrites "empty audit"
echo x | sh "$AU" '1"' >/dev/null 2>&1 && bad "audit issue: bad number rejected" || ok "audit issue: bad number rejected"
echo 'POST_P_issues|500|oops' > "$STUB_DIR/fails"; echo x | sh "$AU" 12 >/dev/null 2>&1 && bad "audit issue: API failure fails" || ok "audit issue: API failure fails"

[ $fail -eq 0 ] && echo "gitlab-adapter: OK" || { echo "gitlab-adapter: FAILURES"; exit 1; }

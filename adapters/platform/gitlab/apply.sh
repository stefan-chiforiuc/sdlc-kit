#!/bin/sh
# GitLab adapter (docs/18). Usage: sh apply.sh plan|apply --yes|check. NOT verified against a live GitLab project.
# Env: SDLC_REPO=group/project (default: origin on gitlab.com), SDLC_PROFILE (default: profiles.yml), SDLC_REQUIRED_CHECKS="harness" (CI job names),
#      SDLC_APPROVERS="User:123 Group:456" (humans who may approve; Premium), SDLC_AGENT_ACCOUNTS="bot1 bot2" or SDLC_NO_AGENTS=1,
#      SDLC_ENVIRONMENTS="production" + SDLC_ENV_REVIEWERS="User:123 Group:456" (Premium) or SDLC_NO_DEPLOY=1,
#      SDLC_GITLAB_TIER=free|premium|ultimate (if the plan cannot be read), SDLC_ACK_UNSUPPORTED="gate ...", GITLAB_TOKEN (apply/check), SDLC_API (https).
# plan needs no token or network. apply needs a Maintainer or Owner token and is for a human, never an agent.
# Exit: 0 ok; 1 drift, failure or undetermined; 3 only the plan's limits remain (ADR 0016).
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../../.." && pwd)
. "$here/lib.sh"
# profiles: installed layout (.sdlc/policy) or kit layout (core/policy)
if [ -f "$here/../../policy/profiles.yml" ]; then prof_default="$here/../../policy/profiles.yml"; else prof_default="$root/core/policy/profiles.yml"; fi
prof_file=${SDLC_PROFILES:-$prof_default}

profile=${SDLC_PROFILE:-$(awk '/^defaults:/{d=1} d&&/profile:/{print $2; exit}' "$prof_file")}
valid "$profile" '^[a-z0-9_-]+$' || die "invalid profile"
pval() { awk -v p="$profile" -v k="$1" '$1==p":"{b=1;next} b&&/^  [a-z]/{b=0} b&&$1==k":"{print $2; exit}' "$prof_file"; }
approvals=$(pval min_human_approvals); selfok=$(pval author_may_approve)
valid "$approvals" '^[1-9][0-9]?$' || die "unknown profile '$profile'"
# GitLab auto-approves a rule with fewer eligible approvers than it requires, and the author is not eligible: so one more is needed
need=$((approvals + 1)); note=""
if [ "$selfok" = true ]; then need=$approvals; note="NOTE: profile $profile lets authors approve their own merge requests and deployments; the cooling-off delay is policy-only (no such timer found in GitLab)."
else selfok=false; fi

req=${SDLC_REQUIRED_CHECKS:-harness}
valid "$req" '^[A-Za-z0-9._/-]+( [A-Za-z0-9._/-]+)*$' || die "SDLC_REQUIRED_CHECKS: CI job names of letters, digits, . _ / - (space separated)"
idlist='^(User|Group):[1-9][0-9]{0,14}( (User|Group):[1-9][0-9]{0,14})*$'
norm() { printf '%s\n' "$@" | sort -u | tr '\n' ' ' | sed 's/ $//'; }   # sorted, unique, space separated
appr=${SDLC_APPROVERS:-}; uids=""; gids=""; nu=0
if [ -n "$appr" ]; then
  valid "$appr" "$idlist" || die "SDLC_APPROVERS must look like 'User:123 Group:456' (numeric ids)"
  appr=$(norm $appr)
  for a in $appr; do case "$a" in User:*) uids="$uids${uids:+,}${a#*:}"; nu=$((nu+1)) ;; *) gids="$gids${gids:+,}${a#*:}" ;; esac; done
  [ -n "$gids" ] || [ $nu -ge $need ] || die "profile $profile needs at least $need approvers in SDLC_APPROVERS: with fewer, GitLab approves the rule automatically"
fi
envs=${SDLC_ENVIRONMENTS:-}; envrev=${SDLC_ENV_REVIEWERS:-}
if [ -n "$envs" ]; then
  valid "$envs" '^[A-Za-z0-9._-]+( [A-Za-z0-9._-]+)*$' || die "SDLC_ENVIRONMENTS: names may only contain letters, digits, . _ - (space separated)"
  for e in $envs; do case "$e" in .|..|-*) die "invalid environment name '$e'" ;; esac; done
  valid "$envrev" "$idlist" || die "SDLC_ENV_REVIEWERS is required with SDLC_ENVIRONMENTS and must look like 'User:123 Group:456'"
  envrev=$(norm $envrev)
fi
case "${SDLC_GITLAB_TIER:-}" in ""|free|premium|ultimate) ;; *) die "SDLC_GITLAB_TIER must be free, premium or ultimate" ;; esac
[ -z "$SDLC_AGENT_ACCOUNTS" ] || valid "$SDLC_AGENT_ACCOUNTS" '^[A-Za-z0-9._-]+( [A-Za-z0-9._-]+)*$' || die "SDLC_AGENT_ACCOUNTS: usernames only (space separated)"

# ---- payloads: every substituted value is validated above (digits, true/false, [A-Za-z0-9._/-])
settings_body='{"only_allow_merge_if_pipeline_succeeds":true,"allow_merge_on_skipped_pipeline":false,"only_allow_merge_if_all_discussions_are_resolved":true,"merge_method":"ff"}'
deployset_body="{\"allow_pipeline_trigger_approve_deployment\":$selfok}"
approvalset_body="{\"allow_author_approval\":$selfok,\"allow_committer_approval\":$selfok,\"allow_overrides_to_approver_list_per_merge_request\":false,\"retain_approvals_on_push\":false,\"selective_code_owner_removals\":false}"
rule=sdlc-human-approval
rule_fields="\"name\":\"$rule\",\"approvals_required\":$approvals,\"user_ids\":[$uids],\"group_ids\":[$gids],\"applies_to_all_protected_branches\":true"
co_on=',"code_owner_approval_required":true'
branch_body() { printf '{"name":"%s","push_access_level":0,"merge_access_level":40,"allow_force_push":false%s}\n' "$1" "$2"; }
one=',"required_approvals":1'
entry() { case "$1" in User:*) printf '{"user_id":%s%s}' "${1#*:}" "$2" ;; Group:*) printf '{"group_id":%s%s}' "${1#*:}" "$2" ;; *) printf '{"access_level":40%s}' "$2" ;; esac; }
entries() { _j=""; for _e in $1; do _j="$_j${_j:+,}$(entry "$_e" "$2")"; done; printf '%s' "$_j"; }
env_body() { printf '{"name":"%s","deploy_access_levels":[%s],"approval_rules":[%s]}\n' "$1" "$(entries "Maintainers $envrev")" "$(entries "$envrev" "$one")"; }

unsupported() { awk '/^[^ #]/{u=($1=="unsupported:")} u&&/^  - [a-z]/{sub(/^  - /,""); sub(/\r$/,""); print}' "$here/manifest.yml"; }
premium_gates="human-approval code-owner-review break-glass-recorded"

# ---- live state shared by apply and check
load() {
  need_token
  fetch project "$proj" || { echo "FAIL cannot read project $repo (see above)" >&2; exit 1; }
  branch=$(v project default_branch)
  valid "$branch" '^[A-Za-z0-9._/-]+$' || { echo "FAIL default branch missing or not a supported name" >&2; exit 1; }
  # plan: read from the namespace (its owners can see it). SDLC_GITLAB_TIER fills in when it is not visible, and may not contradict it.
  # Never inferred from an HTTP error.
  ns=$(v project namespace.id); plan=""; seen=""
  if valid "$ns" '^[0-9]+$' && fetch ns "/namespaces/$ns" 2>"$_dir/nserr"; then plan=$(v ns plan); fi
  case "$plan" in free) seen=free ;; premium|premium_trial) seen=premium ;; ultimate|ultimate_trial) seen=ultimate ;; esac
  tier=${SDLC_GITLAB_TIER:-$seen}; src="namespace plan"
  [ -n "$seen" ] || src="SDLC_GITLAB_TIER, not confirmed by GitLab"
  [ -n "$tier" ] || { cat "$_dir/nserr" >&2; echo "FAIL cannot determine the GitLab plan of $repo (plan: $(shown "${plan:-not visible}")). Set SDLC_GITLAB_TIER=free|premium|ultimate. Nothing was changed." >&2; exit 1; }
  [ -z "$seen" ] || [ "$seen" = "$tier" ] || { echo "FAIL SDLC_GITLAB_TIER=$tier, but GitLab says the plan is $seen. Nothing was changed." >&2; exit 1; }
  paid=1; [ "$tier" != free ] || paid=0
  echo "info project=$repo branch=$branch tier=$tier ($src) profile=$profile"
  fetchall pb "$proj/protected_branches" || { echo "FAIL cannot list protected branches. Nothing was changed." >&2; exit 1; }
}
shown() { printf '%s' "$1" | tr -c 'A-Za-z0-9 :._/*@-' '?' | cut -c1-100; }
# levels PREFIX push|merge|unprotect: "good ID" or "bad ID" per access level. push: only 'No one' (0). merge: 'No one' (stricter, kept) or a
# role from Maintainer up. unprotect: a role from Maintainer up. An entry for a user, group, deploy key or custom role is bad; GitLab sends null
# ids for a group or key the token may not see, so its description is read too.
levels() { rows pb "$1.$2_access_levels" id access_level user_id group_id deploy_key_id member_role_id access_level_description | awk -v k="$2" '
  { g = ($3 $4 $5 $6 == "----") && tolower($7) !~ /^(user|group|deploy_key)$/
    g = g && (k == "push" ? $2 == "0" : ($2 == "40" || $2 == "60" || (k == "merge" && $2 == "0"))); print (g ? "good" : "bad"), $1 }'; }
levels_ok() { _l=$(levels "$1" "$2"); case "$_l" in ""|*bad*) return 1 ;; esac; return 0; }
rule_ok() { levels_ok "$1" push && levels_ok "$1" merge && [ "$(v pb "$1.allow_force_push")" = false ]; }
# every protection rule that matches the default branch (exact, wildcard, inherited). Only * is a wildcard in GitLab. A rule name with ? [ ] or \
# is skipped: the shell would read it as a pattern, and it cannot match a branch name load() accepts.
matching() { for _i in $(items pb); do _n=$(v pb "$_i.name"); case "$_n" in *[]?[\\]*) continue ;; esac; case "$branch" in $_n) echo "$_i" ;; esac; done; }
# env_rows PREFIX ARRAY: "WHO ID REQUIRED" per entry; WHO is User:n, Group:n, Maintainers or other
env_rows() { rows penv "$1.$2" id user_id group_id access_level required_approvals | awk '
  { w = $2 != "-" ? "User:" $2 : $3 != "-" ? "Group:" $3 : $4 == "40" ? "Maintainers" : "other"; print w, $1, $5 }'; }
env_item() { for _i in $(items penv); do [ "$(v penv "$_i.name")" != "$1" ] || { echo "$_i"; return; }; done; }
rule_items() { for _i in $(items rules); do [ "$(v rules "$_i.name")" != "$rule" ] || echo "$_i"; done; }

case "$1" in
  plan)
    echo "# repo=$repo profile=$profile approvals=$approvals required CI jobs=$req"; [ -z "$note" ] || echo "# $note"
    echo "# apply sends these to $api (Maintainer or Owner token, run by a human). <branch> is the project's default branch."
    echo "PUT $proj"; echo "$settings_body"
    if [ "$SDLC_GITLAB_TIER" = free ]; then echo "POST $proj/protected_branches"; branch_body '<branch>'
    else
      echo "POST $proj/protected_branches   # PATCH if it exists; code owner approval needs Premium"; branch_body '<branch>' "$co_on"
      echo "PUT $proj/merge_request_approval_setting   # Premium"; echo "$approvalset_body"
      echo "POST $proj/approval_rules   # Premium; PUT if '$rule' exists"
      if [ -n "$appr" ]; then echo "{\"rule_type\":\"regular\",$rule_fields}"; else echo "# SDLC_APPROVERS is not set: apply requires it on Premium and Ultimate"; fi
      for e in $envs; do echo "POST $proj/protected_environments   # Premium; PUT if it exists"; env_body "$e"; done
      [ -z "$envs" ] || { echo "PUT $proj   # Premium"; echo "$deployset_body"; }
    fi
    [ -n "$envs" ] || echo "# no deployment environments configured (set SDLC_ENVIRONMENTS and SDLC_ENV_REVIEWERS to require a human before a deploy)"
    echo "# GitLab Free enforces only the merge settings and the branch protection. Not enforced there: $premium_gates, deploy approvals. apply and check then exit 3."
    unsupported | while IFS= read -r l; do echo "# UNSUPPORTED on every plan: $l"; done ;;
  apply)
    [ "$2" = "--yes" ] || die "refusing without --yes (run 'plan' first and review)"
    load
    # preflight: read everything and decide before the first change
    stop() { echo "FAIL $* Nothing was changed." >&2; exit 1; }
    own=""
    for i in $(matching); do
      if [ "$(v pb "$i.name")" = "$branch" ] && [ "$(v pb "$i.inherited")" != true ]; then own=$i
      else rule_ok "$i" || stop "protection rule '$(shown "$(v pb "$i.name")")' also matches $branch and allows more, and GitLab applies the most permissive rule. Tighten or remove it first (an inherited rule: in the group)."; fi
    done
    parts=""
    if [ -n "$own" ]; then
      for k in push merge; do
        levels_ok "$own" $k && continue
        [ $paid -eq 1 ] || stop "$branch is already protected with other push or merge levels. GitLab Free documents no API call to change them, and unprotecting the branch first would leave it open. By hand: Settings > Repository > Branch rules > $branch: 'Allowed to merge' = Maintainers, 'Allowed to push and merge' = No one. Then run apply again."
        fixes=""; lv=40; [ $k = merge ] || lv=0
        levels "$own" $k > "$_dir/lv"
        while read -r g id; do
          [ "$g" = bad ] || continue
          valid "$id" '^[0-9]+$' || stop "unreadable $k access level on $branch."
          fixes="$fixes${fixes:+,}{\"id\":$id,\"_destroy\":true}"
        done < "$_dir/lv"
        grep -q '^good' "$_dir/lv" || fixes="$fixes${fixes:+,}{\"access_level\":$lv}"
        parts="$parts${parts:+,}\"allowed_to_$k\":[$fixes]"
      done
      [ "$(v pb "$own.allow_force_push")" = false ] || parts="$parts${parts:+,}\"allow_force_push\":false"
      [ $paid -eq 0 ] || [ "$(v pb "$own.code_owner_approval_required")" = true ] || parts="$parts${parts:+,}${co_on#,}"
    fi
    if [ $paid -eq 1 ]; then
      [ -n "$appr" ] || stop "SDLC_APPROVERS is required on $tier: without named humans, any Developer (an agent too) could approve."
      fetchall rules "$proj/approval_rules" || stop "cannot read the approval rules (see above; wrong SDLC_GITLAB_TIER?)."
      [ "$(rule_items | wc -l)" -le 1 ] || stop "more than one approval rule is named $rule; delete the extra ones."
      rid=""; for i in $(rule_items); do
        rid=$(v rules "$i.id"); valid "$rid" '^[0-9]+$' || stop "unreadable id of approval rule $rule."
        [ "$(v rules "$i.rule_type")" = regular ] || stop "approval rule $rule exists with another type; delete it."
        x=$(v rules "$i.approvals_required"); valid "$x" '^[0-9]+$' || stop "unreadable approval rule $rule."
        [ "$x" -le "$approvals" ] || stop "approval rule $rule requires $x approvals, more than profile $profile ($approvals). Pick a stricter profile or lower it by hand."
      done
      if [ -n "$envs" ]; then fetchall penv "$proj/protected_environments" || stop "cannot read protected environments (403 can also mean CI/CD is turned off)."; fi
    fi
    # changes, one request each; stop at the first failure and say what is already in place
    did=""
    send() { # METHOD PATH BODY LABEL
      call "$1" "$2" "$3" >/dev/null || die "could not set $4. Already applied: ${did:-nothing}. Fix the cause and run apply again."
      echo "applied $4"; did="$did${did:+, }$4"
    }
    if [ -z "$own" ]; then x=""; [ $paid -eq 0 ] || x=$co_on; send POST "$proj/protected_branches" "$(branch_body "$branch" "$x")" "protected branch $branch"
    elif [ -n "$parts" ]; then send PATCH "$proj/protected_branches/$(urlenc "$branch")" "{$parts}" "protected branch $branch"
    else echo "unchanged protected branch $branch"; fi
    send PUT "$proj" "$settings_body" "merge settings"
    if [ $paid -eq 0 ]; then
      echo "apply: GitLab Free settings applied. NOT enforced on this plan (Premium needed): $premium_gates${envs:+, deploy approvals for $envs}. Exit 3." >&2; exit 3
    fi
    send PUT "$proj/merge_request_approval_setting" "$approvalset_body" "approval settings"
    if [ -n "$rid" ]; then send PUT "$proj/approval_rules/$rid" "{$rule_fields,\"remove_hidden_groups\":true}" "approval rule $rule"
    else send POST "$proj/approval_rules" "{\"rule_type\":\"regular\",$rule_fields}" "approval rule $rule"; fi
    # self-approval is switched off before an environment starts to rely on it
    [ -z "$envs" ] || send PUT "$proj" "$deployset_body" "deployment self-approval=$selfok"
    for e in $envs; do
      i=$(env_item "$e")
      if [ -z "$i" ]; then send POST "$proj/protected_environments" "$(env_body "$e")" "environment $e"; continue; fi
      body=""
      for arr in deploy_access_levels approval_rules; do
        want=$envrev; x=$one; [ $arr = approval_rules ] || { want="Maintainers $envrev"; x=""; }
        have=" "; ch=""; env_rows "$i" $arr > "$_dir/rows"
        while read -r w id n; do
          keep=0; case " $want " in *" $w "*) keep=1 ;; esac
          case "$have" in *" $w "*) keep=0 ;; esac
          [ $arr = deploy_access_levels ] || valid "$n" '^[1-9][0-9]*$' || keep=0
          if [ $keep -eq 1 ]; then have="$have$w "; continue; fi
          valid "$id" '^[0-9]+$' || die "environment $e: unreadable $arr entry. Already applied: $did."
          ch="$ch${ch:+,}{\"id\":$id,\"_destroy\":true}"
        done < "$_dir/rows"
        for w in $want; do case "$have" in *" $w "*) ;; *) ch="$ch${ch:+,}$(entry "$w" "$x")" ;; esac; done
        [ -z "$ch" ] || body="$body${body:+,}\"$arr\":[$ch]"
      done
      if [ -n "$body" ]; then send PUT "$proj/protected_environments/$e" "{$body}" "environment $e"; else echo "unchanged environment $e"; fi
    done
    echo "apply: done. Run 'check' now: it verifies what GitLab stored." ;;
  check)
    load
    fail=0; limits=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
    limit() { echo "FAIL $1: PLAN LIMIT: needs GitLab Premium or Ultimate; not enforced here"; limits=1; }
    is() { _v=$(v "$1" "$2"); [ "$_v" = "$3" ] && ok "$4" || bad "$4 (is: $(shown "${_v:-not visible}"))"; }
    is_agent() { _x=$(lower "$1"); for _u in $SDLC_AGENT_ACCOUNTS; do [ "$(lower "$_u")" != "$_x" ] || return 0; done; return 1; }

    # protected-branch, no-bypass: every matching rule counts, because GitLab applies the most permissive one
    n=0; co=0
    for i in $(matching); do
      n=$((n+1)); nm=$(shown "$(v pb "$i.name")")
      levels_ok "$i" push && ok "no-bypass: rule '$nm': nobody can push directly" || bad "no-bypass: rule '$nm' lets someone push directly and skip review, or cannot be read"
      levels_ok "$i" merge && ok "protected-branch: rule '$nm': nobody below Maintainer can merge" || bad "protected-branch: rule '$nm' lets others than Maintainers merge, or cannot be read"
      case "$(levels "$i" unprotect)" in
        "") echo "info rule '$nm': GitLab did not say who may unprotect the branch; not verified" ;;
        *bad*) bad "protected-branch: rule '$nm' lets others than Maintainers unprotect the branch" ;;
        *) ok "protected-branch: rule '$nm': only Maintainers and Owners can unprotect" ;;
      esac
      is pb "$i.allow_force_push" false "protected-branch: rule '$nm': force push off"
      [ "$(v pb "$i.code_owner_approval_required")" != true ] || co=1
    done
    [ $n -gt 0 ] || bad "protected-branch: $branch is not protected"
    is project merge_method ff "protected-branch: fast-forward merges only (linear history)"

    # required-checks
    is project only_allow_merge_if_pipeline_succeeds true "required-checks: the pipeline must succeed"
    is project allow_merge_on_skipped_pipeline false "required-checks: a skipped pipeline does not count"
    is project only_allow_merge_if_all_discussions_are_resolved true "discussions must be resolved"
    if [ "$(v project merge_trains_enabled)" = true ] && [ "$(v project merge_trains_skip_train_allowed)" = true ]; then bad "required-checks: merge trains may be skipped without waiting for the pipeline"; fi
    pid=""; if fetch pipe "$proj/pipelines/latest"; then
      pid=$(v pipe id); [ "$(v pipe ref)" = "$branch" ] || { pid=""; echo "info the latest pipeline is not for $branch" >&2; }
      [ "$(v pipe status)" != skipped ] || echo "info the latest $branch pipeline was skipped"
    fi
    if valid "$pid" '^[0-9]+$' && fetchall jobs "$proj/pipelines/$pid/jobs"; then
      for c in $req; do
        st=""
        for i in $(items jobs); do
          [ "$(v jobs "$i.name")" = "$c" ] || continue
          if [ "$(v jobs "$i.allow_failure")" = false ]; then st=${st:-block}; else st=soft; fi
        done
        case "$st" in
          block) ok "required-checks: job '$c' is in the latest $branch pipeline and can fail it" ;;
          soft) bad "required-checks: job '$c' may fail without failing the pipeline" ;;
          *) bad "required-checks: no job '$c' in the latest $branch pipeline" ;;
        esac
      done
    else bad "required-checks: cannot read the latest pipeline of $branch: jobs not verified: $req"; fi

    # agent-no-admin
    aids=" "
    if [ -z "$SDLC_AGENT_ACCOUNTS" ]; then [ "$SDLC_NO_AGENTS" = 1 ] || bad "agent-no-admin: set SDLC_AGENT_ACCOUNTS (or SDLC_NO_AGENTS=1): agent checks would be vacuous"
    elif fetchall members "$proj/members/all"; then
      for u in $SDLC_AGENT_ACCOUNTS; do
        found=0; ul=$(lower "$u")
        for i in $(awk -F '	' -v u="$ul" '$1 ~ /^\[[0-9-]+\]\.username$/ && tolower($2) == u { sub(/\..*/, "", $1); print $1 }' "$_dir/members"); do
          found=1; al=$(v members "$i.access_level"); aids="$aids$(v members "$i.id") "
          if awk -v p="$i.member_role" 'index($0, p) == 1 && $0 !~ /\tnull$/ { f = 1 } END { exit !f }' "$_dir/members"; then bad "agent-no-admin: agent $u has a custom role; what it allows cannot be verified"
          elif valid "$al" '^[0-9]+$' && [ "$al" -lt 40 ]; then ok "agent-no-admin: agent $u is below Maintainer (level $al)"
          else bad "agent-no-admin: agent $u is Maintainer or Owner, or its level cannot be read"; fi
          [ "$tier" != ultimate ] || grep -q "^\\$i\\.member_role" "$_dir/members" || echo "info agent $u: GitLab did not say whether it has a custom role; not verified"
        done
        [ $found -eq 1 ] || bad "agent-no-admin: agent $u is not among the visible members: its access could not be verified"
      done
    else bad "agent-no-admin: cannot list the project members"; fi

    # human-approval, code-owner-review, break-glass-recorded
    if [ $paid -eq 0 ]; then for g in $premium_gates; do limit "$g"; done
    else
      [ -n "$appr" ] || bad "human-approval: set SDLC_APPROVERS: the approvers cannot be compared"
      if fetchall rules "$proj/approval_rules"; then
        c=$(rule_items | wc -l | tr -d ' '); [ "$c" -eq 1 ] || bad "human-approval: expected one approval rule named $rule, found $c"
        for i in $(rule_items); do
          is rules "$i.approvals_required" "$approvals" "human-approval: approvals=$approvals"
          is rules "$i.rule_type" regular "human-approval: only the named approvers count"
          is rules "$i.applies_to_all_protected_branches" true "human-approval: applies to all protected branches"
          is rules "$i.contains_hidden_groups" false "human-approval: no hidden approver group"
          got=$(norm $(rows rules "$i.users" id | sed 's/^/User:/'; rows rules "$i.groups" id | sed 's/^/Group:/'))
          [ -n "$got" ] && [ "$got" = "$appr" ] && ok "human-approval: approvers are exactly $appr" || bad "human-approval: approvers differ (configured: ${appr:-none} / actual: ${got:-none visible})"
          rows rules "$i.eligible_approvers" username state | awk '$2 == "active" { print $1 }' | sort -u > "$_dir/elig"   # a blocked user cannot approve
          e=$(grep -cvx -e '-' -e '?' "$_dir/elig")
          [ "$e" -ge $need ] && ok "human-approval: $e eligible approvers (at least $need needed)" || bad "human-approval: $e eligible approvers, $need needed: GitLab approves such a rule automatically"
          ! grep -qx -e '-' -e '?' "$_dir/elig" || bad "human-approval: an eligible approver has no readable username"
          while IFS= read -r u; do ! is_agent "$u" || bad "human-approval: agent $u can approve"; done < "$_dir/elig"
        done
      else bad "human-approval: cannot read the approval rules (wrong SDLC_GITLAB_TIER?)"; fi
      if fetch aset "$proj/merge_request_approval_setting"; then
        is aset allow_author_approval.value "$selfok" "human-approval: authors may approve=$selfok"
        is aset allow_committer_approval.value "$selfok" "human-approval: committers may approve=$selfok"
        is aset allow_overrides_to_approver_list_per_merge_request.value false "human-approval: rules cannot be changed per merge request"
        is aset retain_approvals_on_push.value false "human-approval: a push removes approvals"
        is aset selective_code_owner_removals.value false "human-approval: a push removes all approvals, not only code owners'"
      else bad "human-approval: cannot read the approval settings"; fi
      [ $co -eq 1 ] && ok "code-owner-review: required on $branch" || bad "code-owner-review: not required on $branch"
      fetch aud "$proj/audit_events?per_page=1" && head -1 "$_dir/aud" | grep -Eq '^(\[0\]|	\[\]$)' && ok "break-glass-recorded: the project's audit events are readable" || bad "break-glass-recorded: cannot read the project's audit events"
    fi

    # GitLab uses the first of these that exists; it never reads .github/
    f=""; for c in CODEOWNERS docs/CODEOWNERS .gitlab/CODEOWNERS; do [ -f "$c" ] && { f=$c; break; }; done
    if [ -n "$f" ]; then
      ca=0
      # every word that could name an owner, one per line; any character a username cannot hold ends a word
      grep -v '^[[:space:]]*#' "$f" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9._/@-' '\n' > "$_dir/own"
      grep -q '@' "$_dir/own" || { bad "code-owner-review: $f names no owner"; ca=1; }
      for u in $SDLC_AGENT_ACCOUNTS; do
        grep -qxF -e "@$(lower "$u")" "$_dir/own" && { bad "code-owner-review: agent $u in $f"; ca=1; }
      done
      # agents are at most Developers, so the Developer role as an owner can include one
      if [ -n "$SDLC_AGENT_ACCOUNTS" ] && grep -Eqx '@@developers?' "$_dir/own"; then bad "code-owner-review: $f names the Developer role, which can include an agent"; ca=1; fi
      [ $ca -eq 1 ] || ok "$f present, no agent named (members of owner groups and email owners are not checked)"
    else bad "code-owner-review: CODEOWNERS missing (GitLab reads CODEOWNERS, docs/ and .gitlab/, not .github/)"; fi

    # deploy approvals: the part GitLab can enforce is checked here; the whole gate is unsupported (below)
    if [ -z "$envs" ]; then [ "$SDLC_NO_DEPLOY" = 1 ] || bad "deploys: set SDLC_ENVIRONMENTS (or SDLC_NO_DEPLOY=1 if nothing is deployed): deploy approvals would be unchecked"
    elif [ $paid -eq 0 ]; then limit "deploy approvals for $envs"
    elif fetchall penv "$proj/protected_environments"; then
      is project allow_pipeline_trigger_approve_deployment "$selfok" "deploys: whoever starts a pipeline may approve=$selfok"
      for r in $envrev; do
        case "$r" in
          Group:*)
            if fetchall gm "/groups/${r#*:}/members/all"; then
              for i in $(items gm); do u=$(v gm "$i.username"); ! is_agent "$u" || bad "deploys: agent $u is a member of reviewer $r"; done
            else bad "deploys: cannot list the members of reviewer $r: an agent could be one"; fi ;;
          *) case "$aids" in *" ${r#*:} "*) bad "deploys: reviewer $r is an agent" ;; esac ;;
        esac
      done
      for e in $envs; do
        i=$(env_item "$e"); [ -n "$i" ] || { bad "environment $e: not protected"; continue; }
        env_rows "$i" approval_rules > "$_dir/rows"; got=$(cut -d' ' -f1 "$_dir/rows" | sort | tr '\n' ' ' | sed 's/ $//')
        [ "$got" = "$envrev" ] && ! grep -qvE ' [1-9][0-9]*$' "$_dir/rows" && ok "environment $e: each of these must approve: $envrev" || bad "environment $e: approvers differ (configured: $envrev / actual: ${got:-none})"
        got=$(env_rows "$i" deploy_access_levels | cut -d' ' -f1 | sort | tr '\n' ' ' | sed 's/ $//')
        [ "$got" = "$(norm Maintainers $envrev)" ] && ok "environment $e: only Maintainers and the reviewers deploy" || bad "environment $e: deploy access differs (configured: Maintainers $envrev / actual: ${got:-none})"
      done
    else bad "deploys: cannot read protected environments (403 can also mean CI/CD is turned off)"; fi

    # gates this platform cannot enforce (manifest.yml): always printed; each fails unless a human names it (ADR 0016)
    unsupported > "$_dir/uns"; names=" "
    [ -s "$_dir/uns" ] || bad "manifest.yml: the unsupported gates are missing or unreadable"
    while IFS= read -r l; do
      g=${l%%:*}; names="$names$g "
      case " $SDLC_ACK_UNSUPPORTED " in *" $g "*) echo "UNSUPPORTED (acknowledged) $l" ;; *) bad "UNSUPPORTED $l (a human accepts it with SDLC_ACK_UNSUPPORTED=$g)" ;; esac
    done < "$_dir/uns"
    for g in $SDLC_ACK_UNSUPPORTED; do case "$names" in *" $g "*) ;; *) bad "SDLC_ACK_UNSUPPORTED names '$(shown "$g")', which is not an unsupported gate" ;; esac; done
    [ $fail -eq 0 ] || exit 1
    [ $limits -eq 0 ] || { echo "check: no drift, but this plan does not enforce the gates marked PLAN LIMIT. Exit 3." >&2; exit 3; } ;;
  *) die "usage: apply.sh plan|apply --yes|check" ;;
esac

package sdlc.pr_test

import rego.v1

import data.sdlc.pr

cfg(p) := {"profile": p, "agent_accounts": ["bot"], "break_glass_users": ["alice"], "sensitive_paths": ["policy/"]}

base := {"author": "bob", "approvals": [], "checks": [], "changed_paths": [], "code_owner_approved": true, "hours_since_last_push": 100}

test_team_needs_two if {
	d := pr.deny with input as {"config": cfg("team"), "pr": object.union(base, {"approvals": [{"user": "carol"}]})} with data.profiles as data.profiles
	count(d) > 0
}

test_team_two_ok if {
	d := pr.deny with input as {"config": cfg("team"), "pr": object.union(base, {"approvals": [{"user": "carol"}, {"user": "dave"}]})}
	count(d) == 0
}

test_agent_approval_ignored if {
	d := pr.deny with input as {"config": cfg("small"), "pr": object.union(base, {"approvals": [{"user": "bot"}]})}
	count(d) > 0
}

test_author_cannot_self_approve_small if {
	d := pr.deny with input as {"config": cfg("small"), "pr": object.union(base, {"approvals": [{"user": "bob"}]})}
	count(d) > 0
}

test_solo_delay if {
	d := pr.deny with input as {"config": cfg("solo"), "pr": object.union(base, {"approvals": [{"user": "bob"}], "hours_since_last_push": 1})}
	count(d) > 0
}

test_solo_after_delay_ok if {
	d := pr.deny with input as {"config": cfg("solo"), "pr": object.union(base, {"approvals": [{"user": "bob"}]})}
	count(d) == 0
}

test_break_glass_human_ok if {
	d := pr.deny with input as {"config": cfg("team"), "pr": object.union(base, {"break_glass": {"requested": true, "invoker": "alice", "reason": "outage"}})}
	count(d) == 0
}

test_break_glass_agent_denied if {
	d := pr.deny with input as {"config": cfg("team"), "pr": object.union(base, {"break_glass": {"requested": true, "invoker": "bot", "reason": "x"}})}
	count(d) > 0
}

test_failed_check_not_bypassed_by_break_glass if {
	d := pr.deny with input as {"config": cfg("team"), "pr": object.union(base, {"checks": [{"name": "secrets", "required": true, "status": "failure"}], "break_glass": {"requested": true, "invoker": "alice", "reason": "outage"}})}
	count(d) > 0
}

test_sensitive_path_needs_owner if {
	d := pr.deny with input as {"config": cfg("small"), "pr": object.union(base, {"approvals": [{"user": "carol"}], "changed_paths": ["policy/x.rego"], "code_owner_approved": false})}
	count(d) > 0
}

test_sensitive_path_with_owner_ok if {
	d := pr.deny with input as {"config": cfg("small"), "pr": object.union(base, {"approvals": [{"user": "carol"}], "changed_paths": ["policy/x.rego"], "code_owner_approved": true})}
	count(d) == 0
}

test_pending_required_check_denied if {
	d := pr.deny with input as {"config": cfg("small"), "pr": object.union(base, {"approvals": [{"user": "carol"}], "checks": [{"name": "tests", "required": true, "status": "pending"}]})}
	count(d) > 0
}

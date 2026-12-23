#!/bin/sh
# Open an audit issue from `data.sdlc.pr.audit` lines on stdin. Usage: ... | sh audit-issue.sh <merge-request-number>
# Needs GITLAB_TOKEN allowed to create issues. Label 'break-glass'. NOT verified against a live GitLab project.
here=$(cd "$(dirname "$0")" && pwd); . "$here/lib.sh"
mr=${1:?merge request number}; valid "$mr" '^[0-9]+$' || die "merge request must be a number"
# each line is quoted ("> "), so text such as /close or /assign is not at the start of a line, where GitLab would run it as a quick action
body=$(tr -d '\r' | tr '\t' ' ' | tr -d '\001-\010\013\014\016-\037' | sed 's/^/> /' | sed 's/\\/\\\\/g; s/"/\\"/g' | awk '{printf "%s\\n",$0}')
[ -n "$body" ] || { echo "audit: nothing to record" >&2; exit 0; }
need_token
call POST "$proj/issues" "{\"title\":\"audit: MR !$mr bypass or outage merge\",\"description\":\"MR !$mr\\n\\n$body\\nFollow-up review due per policy.\",\"labels\":\"break-glass\"}" >/dev/null || exit 1
echo "audit issue opened for MR !$mr"

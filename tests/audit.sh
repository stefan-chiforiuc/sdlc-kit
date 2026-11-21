#!/bin/sh
# Tests for adapters/agent/claude-code/audit.sh (hook) and core/release/audit-report.sh. Run: sh tests/audit.sh
root=$(cd "$(dirname "$0")/.." && pwd); H="$root/adapters/agent/claude-code/audit.sh"; AR="$root/core/release/audit-report.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
has() { printf '%s' "$1" | grep -q -- "$2"; }
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
mkrepo() { d="$tmp/$1"; mkdir -p "$d"; cd "$d" || exit 1; git init -q .; git config user.email t@t; git config user.name t; git -c core.hooksPath=/dev/null commit -q --allow-empty -m "chore: init"; }
hook() { printf '%s' "$1" | sh "$H"; echo $?; }
bashj() { printf '{"session_id":"s-123","tool_name":"Bash","tool_input":{"command":"%s"}}' "$(esc "$1")"; }
LOG=.sdlc/out/agent-audit.jsonl
jsonl_ok() { python3 -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1])]' "$1" 2>/dev/null; }

mkrepo h1
[ "$(hook "$(bashj 'git status')")" = 0 ] && [ -f $LOG ] && ok "hook logs a tool call and exits 0" || bad "hook logs"
jsonl_ok $LOG && grep -q '"tool":"Bash"' $LOG && grep -q '"session":"s-123"' $LOG && grep -q '"summary":"git status"' $LOG && ok "log line is valid JSON with tool, session and summary" || bad "log line format"
[ "$(hook '{"tool_name":"Bash","agent_id":"a1","agent_type":"developer","tool_input":{"command":"ls"}}')" = 0 ] && tail -1 $LOG | grep -q '"agent":"developer"' && ok "subagent name is logged (agent_type)" || bad "agent field"
[ "$(hook '{"tool_name":"Bash","tool_input":{"command":"echo \"agent_type\": \"x\""}}')" = 0 ] && tail -1 $LOG | grep -q '"agent":""' && ok "agent_type text inside a command is not taken as the agent" || bad "agent field spoofed by command text"
[ "$(hook '{"tool_name":"Bash","agent_type":"developer","tool_input":{"command":"ls","agent_type":"orchestrator"}}')" = 0 ] && tail -1 $LOG | grep -q '"agent":"?"' && ok "two agent_type values are logged as unknown, not guessed" || bad "ambiguous agent field"
[ "$(hook '{"tool_name":"Edit","tool_input":{"file_path":"/p/src/a.js"}}')" = 0 ] && tail -1 $LOG | grep -q '"summary":"/p/src/a.js"' && ok "file_path is the summary for file tools" || bad "file_path summary"
[ "$(hook '{"tool_name":"NotebookEdit","tool_input":{"notebook_path":"/p/n.ipynb"}}')" = 0 ] && tail -1 $LOG | grep -q 'n.ipynb' && ok "notebook_path is the summary for notebook edits" || bad "notebook summary"
# redaction
# fake credentials are assembled at runtime so this file passes the repo's own secrets gate
fake_aws=$(printf 'AKIA%s' ABCDEFGHIJKLMNOP); fake_gh=$(printf 'ghp_%s' abcdefghijklmnopqrstuvwxyz0123456789)
hook "$(bashj "curl -H \"Authorization: Bearer abc123SECRETtoken\" https://x $fake_aws $fake_gh password=hunter2 api_key=sk_live_zzz")" >/dev/null
l=$(tail -1 $LOG)
! printf '%s' "$l" | grep -Eq 'abc123SECRET|AKIAABCDEFGH|ghp_abcdef|hunter2|sk_live_zzz' && printf '%s' "$l" | grep -q 'REDACTED' && ok "secrets are redacted from the log" || bad "redaction ($l)"
hook "$(bashj 'echo QWxhZGRpbjpvcGVuIHNlc2FtZVF1aWNrQnJvd25Gb3hKdW1wc092ZXI=')" >/dev/null; ! tail -1 $LOG | grep -q 'QWxhZGRpbjpvcGVu' && ok "long token-like strings are redacted" || bad "long token redaction"
# short secrets in assignments (any case), URLs, -u user:pass, Basic auth
for c in 'export GITHUB_TOKEN=abc123 API_KEY=hunter2 DB_PASSWORD=pw AWS_SECRET_ACCESS_KEY=zzz' 'export my_token=abc123 Password=hunter2' 'curl https://user:p4ss@example.com/x' 'curl -u admin:letmein https://x' \
  'git clone https://oauth2:tok1@gitlab.com/a/b.git' 'mysql --password=abc123 -h x' 'curl -H "Authorization: Basic dXNlcjpwYXNz" x' 'echo SECRET: s3cr3t'; do
  hook "$(bashj "$c")" >/dev/null; l=$(tail -1 $LOG)
  if printf '%s' "$l" | grep -Eq 'abc123|hunter2|=pw|p4ss|letmein|tok1|dXNlcjpwYXNz|s3cr3t|=zzz'; then bad "short secret leaked: $c"; else ok "redacts: $c"; fi
done
hook "$(bashj 'ssh-keygen -Y verify -f signers -n sdlc-release')" >/dev/null; tail -1 $LOG | grep -q 'ssh-keygen -Y verify -f signers' && ok "ordinary commands mentioning key/auth words are not over-redacted" || bad "over-redaction ($(tail -1 $LOG))"
hook "$(bashj 'echo ñandú ☃ café')" >/dev/null; jsonl_ok $LOG && tail -1 $LOG | grep -q '?' && ok "non-ASCII input keeps the log valid (ASCII-only output)" || bad "non-ASCII input"
# truncation stays valid JSON even mid-escape
long=$(printf 'echo "%s"' "$(printf 'a\\"%.0s' $(seq 1 120))"); hook "$(bashj "$long")" >/dev/null
jsonl_ok $LOG && python3 -c 'import json,sys; l=open(sys.argv[1]).read().splitlines()[-1]; s=json.loads(l)["summary"]; assert 0 < len(s) <= 160' $LOG 2>/dev/null && ok "long commands are truncated to 160 chars and the log stays valid JSON" || bad "truncation"
# the 160-char cut lands exactly on the backslash of an escaped quote: must not leave a dangling backslash
edge=$(printf 'x%.0s' $(seq 1 159)); hook "$(bashj "$edge\"y\"")" >/dev/null
jsonl_ok $LOG && ok "cut in the middle of an escape sequence keeps the log valid JSON" || bad "mid-escape cut"
# never blocks
[ "$(hook '')" = 0 ] && [ "$(hook 'not json at all')" = 0 ] && [ "$(hook '{"tool_name":')" = 0 ] && ok "garbage or empty input never blocks" || bad "garbage input"
mkdir -p "$tmp/nogit"; cd "$tmp/nogit"; [ "$(printf '%s' "$(bashj 'ls')" | sh "$H"; echo $?)" = 0 ] && ok "works outside a git repo (exit 0)" || bad "outside git"
mkrepo h2; mkdir -p .sdlc; chmod 500 .sdlc; [ "$(hook "$(bashj 'ls')")" = 0 ] && ok "unwritable log dir never blocks" || bad "unwritable"; chmod 700 .sdlc
# symlinks: never write through them
mkrepo h3; mkdir -p "$tmp/elsewhere"; mkdir -p .sdlc; ln -s "$tmp/elsewhere" .sdlc/out
[ "$(hook "$(bashj 'ls')")" = 0 ] && [ -z "$(ls -A "$tmp/elsewhere")" ] && ok "symlinked .sdlc/out is not written through" || bad "symlinked out dir"
mkrepo h4; mkdir -p .sdlc/out "$tmp/victim"; echo precious > "$tmp/victim/f"; ln -s "$tmp/victim/f" .sdlc/out/agent-audit.jsonl
[ "$(hook "$(bashj 'ls')")" = 0 ] && [ "$(cat "$tmp/victim/f")" = precious ] && ok "symlinked log file is not written through" || bad "symlinked log file"
mkrepo h5; hook "$(bashj 'ls')" >/dev/null; [ "$(stat -c %a $LOG 2>/dev/null || stat -f %Lp $LOG)" = 600 ] && ok "log file is private (0600)" || bad "log perms"

# ---------- audit-report
mkrepo r1
for i in 1 2 3; do git -c core.hooksPath=/dev/null commit -q --allow-empty -m "feat: human $i"; done
git -c core.hooksPath=/dev/null commit -q --allow-empty -m "feat: agent one

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
git -c core.hooksPath=/dev/null commit -q --allow-empty -m "feat: copilot one

Co-authored-by: Copilot <copilot@github.com>"
git checkout -q -b side; git -c core.hooksPath=/dev/null commit -q --allow-empty -m "feat: on side"; git checkout -q -; git -c core.hooksPath=/dev/null merge -q --no-ff side -m "Merge side" 2>/dev/null
o=$(sh "$AR" 2>&1); [ $? -eq 0 ] && has "$o" "agent-assisted (trailer): 2" && has "$o" "merge commits:            1" && ok "report counts agent-assisted commits (case-insensitive trailers) and merges" || bad "report counts ($o)"
has "$o" "commits (non-merge):      7" && has "$o" "human-only:               5" && ok "report counts totals and human-only" || bad "report totals ($o)"
has "$o" "no local agent audit log" && ok "report says when there is no audit log" || bad "no-log message"
o=$(SDLC_AGENT_TRAILERS='Gemini' sh "$AR" 2>&1); has "$o" "agent-assisted (trailer): 0" && ok "SDLC_AGENT_TRAILERS changes what counts as agent-assisted" || bad "trailer pattern"
o=$(SDLC_AGENT_TRAILERS='Claude;rm' sh "$AR" 2>&1); [ $? -ne 0 ] && ok "invalid trailer pattern rejected" || bad "trailer validation"
o=$(sh "$AR" --range 'HEAD;id' 2>&1); [ $? -ne 0 ] && ok "invalid range rejected" || bad "range validation"
o=$(sh "$AR" --range '--all' 2>&1); [ $? -ne 0 ] && has "$o" "must not start with" && ok "a range that looks like a git option is rejected" || bad "range dash ($o)"
for p in 'a||b' '|a' 'a|'; do o=$(SDLC_AGENT_TRAILERS="$p" sh "$AR" 2>&1); [ $? -ne 0 ] && ok "trailer pattern with an empty alternative rejected: $p" || bad "empty alternative: $p"; done
o=$(sh "$AR" --since 'yesterday' 2>&1); [ $? -ne 0 ] && ok "invalid --since rejected" || bad "since validation"
o=$(sh "$AR" --since 2000-01-01 2>&1); [ $? -eq 0 ] && has "$o" "since 2000-01-01" && ok "--since works" || bad "since works"
o=$(sh "$AR" --bogus 2>&1); [ $? -ne 0 ] && ok "unknown option rejected" || bad "unknown option"
o=$(sh "$AR" --log 2>&1); [ $? -ne 0 ] && has "$o" "missing value" && ok "missing option value rejected" || bad "missing value"
# log section
mkdir -p .sdlc/out; printf '%s\n' '{"ts":"2026-11-19T10:00:00Z","tool":"Bash","session":"a","summary":"x"}' '{"ts":"2026-11-19T10:05:00Z","tool":"Edit","session":"a","summary":"y"}' '{"ts":"2026-11-19T11:00:00Z","tool":"Bash","session":"b","agent":"developer","summary":"z"}' > .sdlc/out/agent-audit.jsonl
o=$(sh "$AR" 2>&1); has "$o" "3 tool-call attempts" && has "$o" "sessions: 2" && has "$o" "first: 2026-11-19T10:00:00Z   last: 2026-11-19T11:00:00Z" && ok "report summarises the audit log" || bad "log summary ($o)"
printf '%s' "$o" | grep -E '^ +[0-9]+ +Bash$' >/dev/null || printf '%s' "$o" | grep -Eq '2 +Bash' && ok "report counts calls per tool" || bad "per-tool counts ($o)"
printf '%s' "$o" | grep -Eq '^ +2 +main$' && printf '%s' "$o" | grep -Eq '^ +1 +developer$' && ok "report counts calls per agent (old lines count as main)" || bad "per-agent counts ($o)"
exit $fail

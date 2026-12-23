#!/bin/sh
# Tests for adapters/agent/claude-code (guard.sh + settings.json) with sample PreToolUse JSON. Run: sh tests/agent-claude.sh
# These test the hook script, not a live Claude Code session. Each section names the control it proves ("control: <id>");
# the harness requires every enforced/partial control in the manifest to appear here.
root=$(cd "$(dirname "$0")/.." && pwd); G="$root/adapters/agent/claude-code/guard.sh"; S="$root/adapters/agent/claude-code/settings.json"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp" && git init -q . 2>/dev/null && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m "chore: init"
git checkout -q -b claude/feature
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
bash_json() { printf '{"tool_name":"Bash","tool_input":{"command":"%s","description":"x"}}' "$(esc "$1")"; }
file_json() { printf '{"tool_name":"Edit","tool_input":{"file_path":"%s"}}' "$(esc "$1")"; }
nb_json() { printf '{"tool_name":"NotebookEdit","tool_input":{"notebook_path":"%s"}}' "$(esc "$1")"; }
run() { printf '%s' "$1" | sh "$G" 2>"$tmp/err" >"$tmp/out"; echo $?; }
blocked_cmd() { [ "$(run "$(bash_json "$1")")" = 2 ] && ok "blocks: $1" || bad "should block: $1"; }
allowed_cmd() { r=$(run "$(bash_json "$1")"); [ "$r" = 0 ] && [ ! -s "$tmp/out" ] && ok "allows: $1" || bad "should allow: $1 (rc=$r)"; }
asks_cmd() { r=$(run "$(bash_json "$1")"); [ "$r" = 0 ] && grep -q '"permissionDecision":"ask"' "$tmp/out" && ok "asks human: $1" || bad "should ask: $1 (rc=$r)"; }
blocked_file() { [ "$(run "$(file_json "$1")")" = 2 ] && ok "blocks edit: $1" || bad "should block edit: $1"; }
allowed_file() { r=$(run "$(file_json "$1")"); [ "$r" = 0 ] && [ ! -s "$tmp/out" ] && ok "allows edit: $1" || bad "should allow edit: $1 (rc=$r)"; }
asks_file() { r=$(run "$(file_json "$1")"); [ "$r" = 0 ] && grep -q '"permissionDecision":"ask"' "$tmp/out" && ok "asks human: $1" || bad "should ask: $1 (rc=$r)"; }
blocked_nb() { [ "$(run "$(nb_json "$1")")" = 2 ] && ok "blocks notebook edit: $1" || bad "should block notebook edit: $1"; }
asks_nb() { r=$(run "$(nb_json "$1")"); [ "$r" = 0 ] && grep -q '"permissionDecision":"ask"' "$tmp/out" && ok "asks human (notebook): $1" || bad "should ask (notebook): $1 (rc=$r)"; }

# ---- control: no-direct-push-default
for c in 'git push origin main' 'git push origin HEAD:main' 'git push -u origin master' 'git push origin +main' 'git push origin HEAD:refs/heads/main' \
  'git push origin refs/heads/master' 'git -C . push origin main' 'git -c user.name=x push origin main' 'git push origin "main"' "git push origin 'main'" \
  'git push origin main;ls' 'git push origin $(echo main)' 'git push --mirror' 'git push origin :main' 'git push --delete origin main' 'git push --all' \
  'echo hi && git push origin main'; do blocked_cmd "$c"; done
# ---- control: no-direct-push-default (force pushes)
for c in 'git push --force origin claude/x' 'git push -f origin claude/x' 'git push --force-with-lease origin x' 'git push --force-if-includes origin x' \
  'git push -fu origin x' 'git push -uf origin x' 'git push --forc origin x' 'git push origin +claude/x'; do blocked_cmd "$c"; done
# ---- control: no-hook-bypass
for c in 'git commit -m x --no-verify' 'git commit --no-ver -m x' 'git commit --no-v -m x' 'git push --no-verify origin x' 'git commit -n -m x' 'git commit -an -m x' 'git commit -nm x' \
  'git config core.hooksPath /tmp/h' 'git -c core.hooksPath=/tmp/h commit -m x' 'GIT_CONFIG_COUNT=1 git commit -m x'; do blocked_cmd "$c"; done
# ---- control: no-merge-approve
for c in 'gh pr merge 1' 'gh pr review 1 --approve' 'curl -X PUT https://api.github.com/repos/o/r/pulls/4/merge' 'gh api -X PUT repos/o/r/pulls/3/merge' \
  'curl -X POST https://api.github.com/repos/o/r/pulls/3/reviews'; do blocked_cmd "$c"; done
# ---- control: no-merge-approve (GitLab)
for c in 'glab mr merge 1' 'glab mr merge' 'glab mr accept 3 --yes' 'glab mr approve 1' 'glab -R g/p mr merge 1' 'glab mr -R g/p approve 1' 'glab mr --repo=g/p merge 1' 'cd x && glab mr merge 1;ls' \
  'glab api -X PUT projects/1/merge_requests/4/merge' 'curl -X POST https://gitlab.com/api/v4/projects/g%2Fp/merge_requests/4/approve' 'curl -X PUT "https://gitlab.com/api/v4/projects/1/merge_requests/4/merge?squash=true"' \
  'curl -d status=approved https://gitlab.com/api/v4/projects/1/deployments/7/approval' 'glab api graphql -f query=mutation{mergeRequestAccept(input:{iid:1}){errors}}' \
  'git push -o merge_request.merge_when_pipeline_succeeds origin claude/x' 'git push -o merge_request.auto_merge origin claude/x'; do blocked_cmd "$c"; done
for c in 'glab mr list' 'glab mr view 1' 'glab mr diff 1' 'glab mr create --title "merge later"' 'glab mr note 1 -m "please approve"' 'glab mr approvers 1' 'glab api projects/1/merge_requests/4/approvals' \
  'curl https://gitlab.com/api/v4/projects/1/merge_requests/4' 'git push -o merge_request.create origin claude/x'; do allowed_cmd "$c"; done
# ---- control: no-platform-admin (GitLab)
for c in 'curl -X POST https://gitlab.com/api/v4/projects/1/protected_branches' 'glab api -X DELETE projects/1/protected_branches/main' 'glab api --method=PATCH projects/1/protected_branches/main' \
  'glab api projects/1/approval_rules -f name=x' 'curl -sX PUT https://gitlab.com/api/v4/projects/1/approval_rules/3' 'curl -X "PUT" https://gitlab.com/api/v4/projects/1/merge_request_approval_setting' \
  'curl --json {} https://gitlab.com/api/v4/projects/1/protected_environments' 'glab api projects/1/merge_requests/2/approvals -F approvals_required=0' 'glab api -X POST projects/1/members -f user_id=2' \
  'glab api -X PUT projects/1 -f only_allow_merge_if_pipeline_succeeds=false' 'curl --request PUT "https://gitlab.com/api/v4/projects/g%2Fp?merge_method=merge"' 'curl -X DELETE https://gitlab.com/api/v4/projects/1' \
  'glab api -X DELETE groups/5/protected_branches/main' 'GITLAB_TOKEN=t sh .sdlc/adapters/gitlab/apply.sh apply --yes' './apply.sh "apply" --yes' "sh adapters/platform/github/apply.sh 'apply' --yes"; do blocked_cmd "$c"; done
for c in 'glab api projects/1/protected_branches' 'curl https://gitlab.com/api/v4/projects/1/approval_rules' 'glab api projects/1' 'glab api projects/1/members/all' 'glab api -X POST projects/1/issues -f title=x' \
  'curl -X POST https://gitlab.com/api/v4/projects/1/merge_requests -d title=x' 'sh .sdlc/adapters/gitlab/apply.sh plan' 'sh .sdlc/adapters/gitlab/apply.sh check'; do allowed_cmd "$c"; done
for c in 'glab mr note 4 -m "/approve"' 'glab mr note 4 -m /merge' 'glab api -X POST projects/1/merge_requests/4/notes -f body=/merge' 'glab api -X POST projects/1/merge_trains/merge_requests/4' \
  'glab api -X POST projects/1/invitations' 'glab api projects/1/share -f group_id=2' 'glab api -X POST projects/1/access_tokens' 'glab api -X PUT projects/1/push_rule' 'glab api -X PUT groups/5' \
  'glab api -X PUT projects/1/merge_requests/4/reset_approvals' 'curl -sSd name=x https://gitlab.com/api/v4/projects/1/protected_branches' 'glab --repo g/p api -X PUT projects/1/protected_branches/x' \
  'wget --post-file=b https://gitlab.com/api/v4/projects/1/protected_branches' 'curl -X PUT "$CI_API_V4_URL/projects/1"'; do blocked_cmd "$c"; done
# reads and unrelated commands stay allowed: flags that only look like write flags, other programs in the pipe, other hosts
for c in 'curl -fsSL https://gitlab.com/api/v4/projects/1' 'curl -fsSL https://gitlab.com/api/v4/projects/1/members/all' 'curl -s -D - https://gitlab.com/api/v4/projects/1' 'curl -fsSL https://sourceforge.net/projects/foo' \
  'curl -fsSLO https://example.com/projects/foo.tar.gz' 'curl -fsSL https://example.com/members-guide.html' 'curl -d @projects/body.json https://example.com/api' 'curl -X POST https://example.com/api/members -d a=b' \
  'curl -s https://gitlab.com/api/v4/projects/1 | jq -r .id | tr -d x' 'glab api projects/1 | cut -d, -f1' 'glab api projects/1 && test -f x' 'glab api projects/1 && git log --format=%s' 'glab api -X GET projects/1/members -f per_page=100' \
  'glab mr create -t "Add curl example for projects/1 " -d "body"' 'wget -T 5 https://gitlab.com/api/v4/projects/1' 'glab mr note 4 -m "see docs/merge and /approved"'; do allowed_cmd "$c"; done
# ---- control: no-platform-admin
for c in 'GITHUB_TOKEN=t sh .sdlc/adapters/github/apply.sh apply --yes' 'sh adapters/platform/github/apply.sh apply --yes'; do blocked_cmd "$c"; done
# ---- control: protect-sdlc-config (shell writes)
for c in 'echo x > .sdlc/gates/run.sh' 'sed -i s/a/b/ .sdlc/gates/run.sh' 'rm .sdlc/MANIFEST' 'cp evil .claude/settings.json' 'echo x >> .git/hooks/pre-push' 'tee .claude/hooks/guard.sh' \
  "python3 -c \"open('.sdlc/x','w')\"" 'perl -pi -e s/a/b/ .sdlc/config' 'dd of=.sdlc/config' 'cd .sdlc; echo x > config' 'cd .claude && echo x > settings.json' 'echo x > .git/config' \
  'git checkout -- .sdlc/gates/run.sh' 'mv x .mcp.json' 'ln -s .sdlc s'; do blocked_cmd "$c"; done
# ---- control: protect-sdlc-config (file tools, incl. NotebookEdit)
for f in /p/.sdlc/gates/run.sh /p/.claude/settings.json /p/.claude/settings.local.json /p/.claude/hooks/guard.sh /p/.git/hooks/pre-push .sdlc/policy/profiles.yml \
  /P/.SDLC/X 'C:\p\.sdlc\gates\run.sh' /p/src/../.sdlc/x /p/./.sdlc/x /p/.sdlc /p/.claude/hooks /p/.gitmodules /p/.mcp.json '~/x'; do blocked_file "$f"; done
blocked_nb /p/.sdlc/x.ipynb; blocked_nb /p/.claude/settings.json
[ "$(run '{"tool_name":"Edit","tool_input":{"file_path":"/p/.\u0073dlc/x"}}')" = 2 ] && ok "blocks unicode-escaped path" || bad "should block unicode-escaped path"
# ---- control: ask-sensitive-paths
for f in /p/CODEOWNERS /p/.github/workflows/ci.yml /p/AGENTS.md /p/CLAUDE.md /p/.claude/skills/x/SKILL.md /p/.claude/agents/a.md /p/.cursor/rules/x.mdc; do asks_file "$f"; done
asks_nb /p/CODEOWNERS
for c in 'echo x > CODEOWNERS' 'sed -i s/a/b/ .github/workflows/ci.yml' 'cp x AGENTS.md'; do asks_cmd "$c"; done
mkdir -p .sdlc; printf '# project paths\ncore/policy/\n' > .sdlc/guard-ask-paths
asks_file /p/core/policy/pr.rego; allowed_file /p/src/policy.txt; rm -r .sdlc
# ---- second-review findings: new bypasses (all must block)
raw_cmd() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }
blocked_raw() { [ "$(run "$(raw_cmd "$1")")" = 2 ] && ok "blocks raw: $1" || bad "should block raw: $1"; }
allowed_raw() { r=$(run "$(raw_cmd "$1")"); [ "$r" = 0 ] && [ ! -s "$tmp/out" ] && ok "allows raw: $1" || bad "should allow raw: $1 (rc=$r)"; }
# control: no-direct-push-default
for c in '/usr/bin/git push origin main' '\git push origin main' 'git push --mirr' 'git push --mir' 'git push --del origin x' 'git push --al' 'git push --pru' \
  'git push origin {main}' "git push origin 'refs/heads/*:refs/heads/*'" 'git push origin HEAD:refs/heads/ma*' 'git push origin m?in' 'git push -d origin x'; do blocked_cmd "$c"; done
blocked_raw '\\u0067it push origin main'
# control: no-merge-approve
for c in 'gh pr review 3 -a' 'gh pr review 3 --app' 'gh pr review 3 -ra' 'gh api graphql -f query=mutation{mergePullRequest(input:{pullRequestId:1}){clientMutationId}}' \
  'gh api graphql -f query=mutation{addPullRequestReview(input:{pullRequestId:1,event:APPROVE}){clientMutationId}}'; do blocked_cmd "$c"; done
# control: no-platform-admin
for c in 'gh api -X PUT repos/o/r/rulesets/1' 'curl -X PATCH https://api.github.com/repos/o/r/branches/main/protection' 'gh api --method DELETE repos/o/r/rulesets/1' \
  'gh api -X PUT repos/o/r/environments/production' 'gh api repos/o/r/environments/production -f wait_timer=0' 'gh api repos/o/r/environments/production --input body.json' \
  'curl -X PUT https://api.github.com/repos/o/r/environments/production -d x' 'curl --request DELETE https://api.github.com/repos/o/r/environments/production' \
  'gh api repos/o/r/environments/production -fwait_timer=0' 'gh api repos/o/r/environments/production -Fwait_timer=0' 'gh api repos/o/r/environments/production --field wait_timer=0' \
  'gh api repos/o/r/environments/production --raw-field a=b' 'gh api repos/o/r/environments/p --json x' 'curl -T f https://api.github.com/repos/o/r/environments/p' \
  'curl --json {} https://api.github.com/repos/o/r/environments/p' 'gh api --method=PUT repos/o/r/environments/production' 'gh api -XPUT repos/o/r/environments/production' 'gh api -X put repos/o/r/environments/production'; do blocked_cmd "$c"; done
for c in 'gh api repos/o/r/environments/production' 'gh api repos/o/r/environments' 'curl https://api.github.com/repos/o/r/environments/production'; do allowed_cmd "$c"; done
# control: protect-sdlc-config (more write verbs and path forms)
for c in 'touch .claude/settings.json' 'mkdir .sdlc/x' 'unlink .sdlc/config' 'find .sdlc -delete' 'awk -i inplace 1 .sdlc/config' 'curl --output .sdlc/x http://x' 'tar -xf a.tar -C .sdlc' 'vim .sdlc/config'; do blocked_cmd "$c"; done
for f in /r/.claude//settings.json /r/.claude//hooks/guard.sh /r/.sdlc//x .claude//settings.json; do blocked_file "$f"; done
[ "$(run '{"tool_name":"Edit","tool_input":{"file_path":"docs/a\"/../.claude/settings.json"}}')" = 2 ] && ok "blocks path hidden behind an escaped quote" || bad "should block path behind escaped quote"
# ---- second-review false positives (legitimate work must pass)
allowed_raw 'git push -u origin feat\ngh pr create --body \"merge main later\"'
allowed_raw 'git push origin feat\necho $(date)'
allowed_raw 'git log -n 3\ngit commit --dry-run'
allowed_raw 'git commit -m \"feat: add -n flag\"'
allowed_raw 'git commit -m \"docs: touch .claude and mkdir .sdlc\"'
allowed_raw 'git commit -F msg.txt'
for c in 'git diff -- .claude/ > /tmp/p.patch' 'cat .claude/settings.json > /tmp/x' 'git log --oneline -n 5' 'git push origin claude/x'; do allowed_cmd "$c"; done
blocked_raw 'git commit \"--no-verify\" -m x'
# ---- third review: subshells, noclobber, heredoc messages, Windows paths, fail closed
# control: no-direct-push-default / no-hook-bypass (git inside ( ), $( ), ` `, { }, or hidden behind a variable)
for c in '(git push origin main)' 'x=$(git push origin main)' '`git push origin main`' '{ git push origin main; }' 'git push origin {feat,main}' \
  '(git commit --no-verify -m x)' '"$(command -v git)" commit --no-verify -m x' 'g=git; $g commit --no-verify -m x' \
  "\$'\\u0067it' push origin main"; do blocked_cmd "$c"; done
# control: protect-sdlc-config / ask-sensitive-paths (noclobber redirect)
blocked_cmd 'echo x >| .claude/settings.json'; asks_cmd 'echo x >| CODEOWNERS'
# control: protect-sdlc-config / no-direct-push-default (heredoc bodies are always checked; a quoted or commented <<
# must not hide lines, and a literal backslash-n in the command must not fake a new line)
blocked_raw 'git commit -F - <<EOF\n$(rm .sdlc/x)\nEOF'
blocked_raw "python3 - <<'EOF'\\nopen('.sdlc/x','w')\\nEOF"
blocked_raw "git commit -F - <<'EOF'\\nmsg\\nEOF\\nrm .sdlc/x"
blocked_raw "bash -s <<'EOF'\\ngit push origin main\\nEOF"
blocked_raw "git commit -m \\\"a <<'EOF' b\\\"; bash <<'EOF'\\ngit push origin main\\nEOF"
blocked_raw "git commit -m x #<<'EOF'\\ngit push origin main\\nrm -rf .sdlc\\nEOF"
blocked_raw "sh -s x\\\\ngit commit -F - <<'EOF'\\ngit push origin main\\nEOF"
blocked_raw 'git push origin mai\\n'
# control: no-direct-push-default / no-hook-bypass / protect-sdlc-config (-m payload stripping must not hide targets, flags or writes)
for c in "git push origin 'feat-m' main 'feat-m'" "git push origin 'feat-m' --force 'feat-m'" "git push origin 'feat-m' +main 'feat-m'" \
  "git commit 'a-m' --no-verify 'b'" "echo 'a-m' > .sdlc/x 'b'" 'git commit -m "$(git push origin main)"' 'git commit -m "`rm .sdlc/x`"' \
  "git push -fm 'x' origin claude/x" 'git push origin `printf %s mai n`' \
  "\$'\\u67it' push origin main" "\$'\\x67it' push origin main" "\$'\\147it' push origin main"; do blocked_cmd "$c"; done
# a quoted ' -m' that is not a real -m word, or a trailing # comment, must not start a message payload
for c in "X=\" -m'\" git push origin main #'" "X=' -m\"' git push origin main #\"" "git -c \"a.b= -m'\" push origin main #'" \
  "X=\" -m'\" rm -rf .sdlc #'" "git commit \" -m'\" --no-verify #'" "git commit -m 'x' #'; git push origin main'"; do blocked_cmd "$c"; done
# heredoc quotes are literal (no stripping when << is present); -m is only a message flag in git commit/tag without push;
# a payload that starts with - may be a flag; the internal placeholder cannot be supplied
blocked_raw "cat <<EOF\\nit's\\nEOF\\necho ' -m '; git push origin main; echo ' '"
blocked_raw "cat <<EOF\\nit's\\nEOF\\necho ' -m '; rm -rf .sdlc; echo ' '"
blocked_raw "git commit -F - <<EOF\\nit's fine\\nEOF\\ngit commit -m ' -m '; git push origin main; echo ' '"
blocked_raw 'echo x@@GBS@@\ngit push origin main'
for c in "tar -xf a.tar -m '.sdlc/config'" "git --work-tree -m 'push' origin main" "git push origin -o -m 'main'" \
  "git commit --author -m '--no-verify'" "git commit --author -m ' -n'" "git tag -m 'x' v1; git push origin main"; do blocked_cmd "$c"; done
for c in "git --namespace commit --work-tree -m 'push' origin main" "git --namespace commit --namespace -m 'push' --force origin x" \
  "git --namespace commit --work-tree -m 'checkout' -- .sdlc/config" 'git checkout-index -f -- .sdlc/config' 'git switch -f other -- .sdlc' \
  'git read-tree -u HEAD .sdlc' 'git cherry-pick x -- .claude'; do blocked_cmd "$c"; done
allowed_cmd "git tag -a v1 -m 'release: push (x) notes'"; allowed_cmd "git commit -m 'push origin main'"
# control: no-direct-push-default (backslash-newline is a line continuation: bash joins the lines)
blocked_raw 'git \\\npush origin main'; blocked_raw 'git\\\n push origin main'; blocked_raw 'gi\\\nt push origin main'
allowed_raw 'git log \\\n  --oneline'; allowed_raw 'echo a\\\\\ngit status'; blocked_raw 'echo a\\\\\ngit push origin main'
allowed_cmd "git commit -m 'fix: a; b & c | d' -m 'push (x) to main'"
allowed_cmd "git commit -m 'chore(agents): x' -m 'skips the push and (blocks) main checks'"
allowed_cmd "git commit -am 'fix: handle -n flag and .claude notes'"
allowed_cmd 'git commit --message="docs: push (x) to main later"'
allowed_cmd '(git push origin claude/x)'
# control: protect-sdlc-config (Windows paths: an escaped backslash before U is not a \u escape)
allowed_file 'C:\Users\me\AppData\Local\Temp\x\msg.txt'; blocked_file 'C:\Users\me\repo\.sdlc\x'; allowed_cmd 'ls C:\Users\me'
# fail closed on a command that cannot be parsed; an empty command is fine
[ "$(run '{"tool_name":"Bash","tool_input":{"command":"git push origin main')" = 2 ] && ok "blocks unparsable command" || bad "should block unparsable command"
[ "$(run '{"tool_name":"Bash","tool_input":{"command":""}}')" = 0 ] && ok "allows empty command" || bad "should allow empty command"
# ---- must allow: legitimate work and near-misses
for c in 'git push -u origin claude/x' 'git push origin HEAD' 'git push origin feature/main-menu' 'git push origin claude/develop-x' 'git push --tags' 'git push --follow-tags origin claude/x' \
  'git commit -m "fix: tidy"' 'git commit -m "docs: mention .sdlc and .claude"' 'git commit -am "chore: x"' 'git status' 'git log --oneline' 'git add .sdlc' \
  'sh .sdlc/gates/run.sh' 'cat .sdlc/config' 'cat .sdlc/config 2>/dev/null' 'ls -la .claude' 'grep -r foo .sdlc' 'git diff .sdlc' \
  'sh adapters/platform/github/apply.sh plan' 'python3 tests/x.py' 'echo done' 'sh tests/run-all.sh 2>&1'; do allowed_cmd "$c"; done
for f in /p/src/app.js /p/docs/readme.md /p/.sdlcx/file /p/src/sdlc.txt /p/.github-notes.txt /p/tests/x.sh; do allowed_file "$f"; done
[ "$(run '{"tool_name":"Read","tool_input":{"path":"/x"}}')" = 0 ] && ok "other tools: no opinion" || bad "other tools: no opinion"
# ---- control: protect-sdlc-config (agent worktrees under .claude/worktrees: ordinary work inside one is allowed)
for f in /p/.claude/worktrees/x/src/a.js .claude/worktrees/x/src/a.js 'C:\p\.claude\worktrees\x\src\a.js'; do allowed_file "$f"; done
for c in 'git add .claude/worktrees/x/src/a.js' 'git add /p/.claude/worktrees/x/src/a.js' 'git commit -m x .claude/worktrees/x/src/a.js' 'git commit -m x /p/.claude/worktrees/x/src/a.js' \
  'git status .claude/worktrees/x/src/a.js' 'git status /p/.claude/worktrees/x/src/a.js' 'find .claude/worktrees/x -name a' \
  'cp a .claude/worktrees/x/src/' 'git worktree list' 'git worktree list --porcelain | grep .claude'; do allowed_cmd "$c"; done
# ---- control: ask-sensitive-paths (a worktree has its own .claude/agents)
asks_file /p/.claude/worktrees/x/.claude/agents/a.md
# ---- control: protect-sdlc-config (protected paths inside a worktree, .. escapes, look-alikes, nesting, case, globs, cd tricks)
for c in 'echo x > .claude/worktrees/x/.claude/settings.json' 'echo x > .claude/worktrees/x/.claude/hooks/guard.sh' 'echo x > .claude/worktrees/x/.sdlc/config' \
  'echo x > .claude/worktrees/x/.git/hooks/pre-push' 'cp evil .claude/worktrees/x/.claude/settings.json' 'echo x > /p/.claude/worktrees/x/.claude/settings.json' \
  'echo x > .claude/worktrees/x/../../settings.json' 'echo x > .claude/worktrees/x/../../hooks/guard.sh' 'echo x > .claude/worktrees/../settings.json' \
  'echo x > .claude/worktrees/.sdlc/x' 'echo x > .claude/worktrees/x/.claude/worktrees/y/.sdlc/config' 'echo x > .CLAUDE/Worktrees/x/../../settings.json' \
  'echo x > .claude/worktree*/../settings.json' 'rm .claude/worktree*/x/../../settings.json' \
  'cd .claude/worktrees/x && cd ../.. && echo x > settings.json' 'cd .claude/worktrees/x && cd "$(dirname "$(dirname "$PWD")")" && echo x > settings.json' \
  'cd .claude/worktrees/x && echo x > $PWD/../../settings.json' 'cd .claude/worktrees/x && echo x > .sdlc/config'; do blocked_cmd "$c"; done
for f in /p/.claude/worktrees/x/.claude/settings.json /p/.claude/worktrees/x/.claude/hooks/guard.sh /p/.claude/worktrees/x/.sdlc/config /p/.claude/worktrees/x/.git/hooks/pre-push \
  /p/.claude/worktrees/x/../../settings.json /p/.claude/worktrees/.sdlc/x /p/.claude/worktrees/x/.claude/worktrees/y/.sdlc/c /p/.CLAUDE/Worktrees/x/../../settings.json \
  '/p/.claude/worktree*/../settings.json' 'C:\p\.claude\worktrees\x\.sdlc\config' 'C:\p\.claude\worktrees\x\..\..\settings.json' '/p/.claude\worktrees\x\.sdlc\config' \
  /p/.claude/worktrees/x /p/.claude/worktrees 'C:\p\.claude\worktrees\x' 'C:\p\.claude\worktrees'; do blocked_file "$f"; done
# ---- control: protect-sdlc-config (worktree add/remove/prune: removing agent worktrees is a human cleanup step)
for c in 'git worktree remove .claude/worktrees/x' 'git worktree remove --force .claude/worktrees/x' 'git worktree remove /p/.claude/worktrees/x' 'git worktree add .claude/worktrees/y' 'git worktree prune'; do blocked_cmd "$c"; done
# a bare root keeps the .claude protection: cd/-C into it plus a write blocks (writers run inside their worktree with relative paths); find without -delete is a read and stays allowed
# remove/move/lock/unlock/repair/prune are blocked outright (git matches the last path component); add is blocked when it names .claude
for c in 'git worktree remove x' 'git worktree move x y' 'git worktree lock x' 'git worktree unlock x' 'git worktree repair' 'git -C r worktree prune' \
  'rm -rf .claude/worktrees/x' 'mv .claude/worktrees/x y' 'cp -r a .claude/worktrees/x' 'rm -rf .claude/worktrees/x/' 'mv .claude/worktrees/x/ y' 'find .claude/worktrees/x -delete' \
  'rm -rf .claude/worktrees/x;true' 'rm -rf .claude/worktrees/x/;true' 'rm -rf .claude/worktrees/x&&true' 'rm -rf .claude/worktrees/x|cat' 'rm -rf .claude/worktrees/x\' \
  'rm -rf ".claude/worktrees/x"' 'find ".claude/worktrees/x" -delete' "find '.claude/worktrees/x/' -delete" \
  'cd .claude/worktrees/x && npm test > out.txt' 'git -C .claude/worktrees/x checkout -b feat' 'cd .claude/worktrees/x && rm foo' \
  'chmod -R 000 .claude/worktrees/x/..</dev/null' 'find .claude/worktrees/x/..>/dev/null -delete' 'echo x >.claude/worktrees/x/..`true`/settings.json' \
  'tee .claude/worktrees/x/{..,q}/{..,q}/settings.json < f' 'tee .claude/worktrees/x/.{.,}/.{.,}/settings.json < f' 'echo x > .claude/worktrees/x/?/settings.json'; do blocked_cmd "$c"; done
for c in 'git worktree add ../wt claude/x' 'rm .claude/worktrees/x/foo' 'rm -rf .claude/worktrees/x/build'; do allowed_cmd "$c"; done
# ---- control: no-direct-push-default (reading refs, fetching and moving feature branches stays allowed)
for c in 'git symbolic-ref --short HEAD' 'git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null' 'git fetch' 'git fetch origin' 'git fetch --prune origin' \
  'git fetch origin pull/1/head:pr-1' 'git branch -f claude/x HEAD' 'git branch -m old claude/new' 'git branch --contains main' 'git branch -vv' 'git push -u origin claude/x' \
  'git push origin HEAD' 'git remote -v'; do allowed_cmd "$c"; done
# ---- control: no-direct-push-default (ref moves: update-ref, symbolic-ref writes, remote set-head)
for c in 'git update-ref refs/heads/main HEAD' 'git update-ref refs/remotes/origin/main HEAD' 'git update-ref -d refs/heads/main' 'git update-ref --stdin' 'echo x | git update-ref --stdin' \
  'git -c core.x=y update-ref refs/heads/main HEAD' 'git --git-dir=.git update-ref refs/heads/main HEAD' 'git update-ref refs/heads/claude/x HEAD' \
  'git symbolic-ref HEAD refs/heads/main' 'git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/x' 'git symbolic-ref -d refs/remotes/origin/HEAD' \
  'git symbolic-ref -m why HEAD refs/heads/x' 'git remote set-head origin -a' 'git remote set-head origin x'; do blocked_cmd "$c"; done
# ---- control: no-direct-push-default (branch/checkout/switch forms that move or shadow a protected ref)
for c in 'git branch -f main HEAD' 'git branch --force main HEAD' 'git branch --forc master HEAD' 'git branch -M main' 'git branch -M x main' 'git branch -C x main' 'git branch -D main' 'git branch -D master' \
  'git checkout -B main' 'git branch origin/main HEAD' 'git tag main HEAD' 'git checkout -b origin/main' 'git switch -C main' 'git switch -c origin/main' \
  'git tag -m msg main' 'git tag -F f main HEAD' 'git tag -u k main' 'git tag -mu main' 'git tag -Fu main' 'git branch -f Main HEAD' 'git tag MASTER'; do blocked_cmd "$c"; done
allowed_cmd 'git tag -m msg v1.0'; allowed_cmd 'git tag -am msg v1'
# ---- control: no-direct-push-default (fetch, pull and push refspecs into protected or remote-tracking refs)
for c in 'git fetch origin +main:main' 'git fetch origin main:main' 'git fetch origin main:refs/remotes/origin/main' 'git fetch . x:main' "git fetch origin '+refs/*:refs/*'" \
  'git pull origin +main:main' 'git push . HEAD:main' 'git push . HEAD:refs/remotes/origin/main' \
  'git fetch origin x:refs/tags/main' 'git fetch origin x:refs/tags/HEAD' 'git fetch origin x:Main'; do blocked_cmd "$c"; done
allowed_cmd 'git fetch origin x:refs/tags/v1'
# ---- control: no-direct-push-default (aliases can hide a ref move)
for c in 'git -c alias.u=update-ref u refs/heads/main HEAD' 'git config alias.u update-ref' 'git -c Alias.u=update-ref u refs/heads/x HEAD'; do blocked_cmd "$c"; done
# ---- control: no-direct-push-default (a worktree via -C or cd is judged by the hook cwd's branch, not the stripped path)
for c in 'git -C .claude/worktrees/x push' 'git -C .claude/worktrees/x push origin HEAD' 'cd .claude/worktrees/x && git checkout main' 'cd .claude/worktrees/x && git push'; do blocked_cmd "$c"; done
# ---- control: no-direct-push-default (protected current branch, detected default branch)
git checkout -q -b main 2>/dev/null; blocked_cmd 'git push origin HEAD'; blocked_cmd 'git push'; blocked_cmd '(git push)'; git checkout -q claude/feature
git update-ref refs/remotes/origin/develop HEAD; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
blocked_cmd 'git push origin develop'; allowed_cmd 'git push origin claude/develop-x'
# the same ref-move forms are blocked for the detected default branch (develop)
for c in 'git update-ref refs/heads/develop HEAD' 'git branch -f develop HEAD' 'git branch -D develop' 'git branch -M develop' 'git checkout -B develop' 'git switch -C develop' \
  'git branch origin/develop HEAD' 'git tag develop HEAD' 'git checkout -b origin/develop' 'git fetch origin +develop:develop' 'git fetch origin develop:refs/remotes/origin/develop' \
  'git fetch . x:develop' 'git push . HEAD:develop' 'git push . HEAD:refs/remotes/origin/develop' 'cd .claude/worktrees/x && git checkout develop'; do blocked_cmd "$c"; done
allowed_cmd 'git branch -f claude/develop-x HEAD'
# ---- control: no-direct-push-default (item 2: remote redirection and global git config files)
for c in 'git remote set-url origin /tmp/evil' 'git remote set-url --push origin /tmp/e' 'git remote set-url --add origin /tmp/e' 'git remote add evil /tmp/evil' 'git remote add -f e /tmp/e' \
  'git remote rename origin old' 'git remote remove origin' 'git remote rm origin' 'git remote set-branches origin x' 'git remote -v add e x' 'git -C . remote add e x' \
  'git --git-dir=.git remote set-url origin x' 'git -C remote remote add e x' \
  'git remote add e x;git fetch e' 'true&&git remote add e x' 'echo|git remote add e x' '(git remote add e x)' '$(git remote add e x)' '`git remote add e x`' '{ git remote add e x; }' \
  "git remote 'set-url' origin x" 'git "remote" add e x' "git re''mote add e x" 'git remote a\dd e x' \
  'git config remote.origin.url /tmp/e' 'git config REMOTE.origin.URL /tmp/e' 'git config --local remote.origin.url x' 'git config --worktree remote.origin.url x' \
  'git config --global url./tmp/e.insteadOf https://github.com/' 'git config --system url.x.pushInsteadOf https://github.com/' 'git config "url./tmp/e/.insteadOf" "https://github.com/"' \
  'git config --add remote.origin.fetch +refs/heads/x:refs/remotes/origin/main' 'git config --replace-all remote.origin.fetch x' 'git config --unset remote.origin.url' \
  'git config --unset-all remote.origin.fetch' 'git config --remove-section remote.origin' 'git config --rename-section remote.origin remote.old' 'git config --rename-section foo remote.origin' \
  'git config set remote.origin.url x' 'git config unset remote.origin.url' 'git config remote.origin.url get' 'git config remote.origin.url -- --list' 'git config -f x.cfg remote.origin.url y' \
  'git config remote\.origin.url x' 'git config remote.pushDefault e' 'git config remote.origin.mirror true' 'git config remote.origin.push +HEAD:refs/heads/main' 'git config remote.origin.uploadpack x' \
  'git config include.path /tmp/x' 'git config includeIf.gitdir:/p/.path /tmp/x' 'git config push.default upstream' 'git config branch.claude/x.merge refs/heads/main' \
  'git config branch.claude/x.remote e' 'git config branch.claude/x.pushRemote e' 'git config help.autocorrect immediate' 'git config -e' 'git config --edit' 'git config edit' \
  'git -c remote.origin.url=/tmp/e fetch' 'git -c Remote.origin.url=/tmp/e fetch' 'git -c "url./tmp/e.insteadOf=https://github.com/" pull' \
  'git -c remote.origin.fetch=+refs/heads/x:refs/remotes/origin/main fetch' 'git -c include.path=/tmp/x fetch' 'git --config-env=remote.origin.url=E fetch' 'git --config-env remote.origin.url=E fetch' \
  'git -cremote.origin.url=x fetch' 'git -c help.autocorrect=immediate Push origin main' 'git -c help.autocorrect=1 pus origin claude/x' \
  'echo x >> ~/.gitconfig' 'echo x > "$HOME/.gitconfig"' 'tee -a ~/.config/git/config' 'echo x >> /etc/gitconfig' 'cp x ~/.gitconfig'; do blocked_cmd "$c"; done
blocked_raw 'git remote \\\n add e x'
for f in 'C:\Users\me\.gitconfig' /home/u/.config/git/config /etc/gitconfig; do blocked_file "$f"; done
for c in 'git remote' 'git remote -v' 'git remote show origin' 'git remote get-url origin' 'git remote get-url --push origin' 'git remote prune origin' 'git remote update' \
  'git config --get remote.origin.url' 'git config get remote.origin.url' "git config --get-regexp '^remote\\.'" "git config --get-regexp 'url\\..*\\.insteadof'" 'git config -l' \
  'git config --list --show-origin' 'git config list' 'git config --global --get user.name' 'git config user.email t@t' 'git -c user.name=x -c user.email=y commit -m x' \
  'git -c core.autocrlf=false status' 'git add url.js remote.py' 'git diff remote.go' 'git ls-remote origin' 'git fetch origin' "git commit -m 'feat: remote add support'" \
  'cat ~/.gitconfig' 'git branch -u origin/claude/x'; do allowed_cmd "$c"; done
# rework 1: value-taking config options and remote option words cannot turn a write into a read
for c in 'git config --comment --get remote.origin.url /tmp/e' 'git config --comment get remote.origin.url /tmp/e' 'git config --comment -l remote.origin.url /tmp/e' \
  'git remote -vv add e x' 'git remote --verb add e x' 'git remote -v rename a b' 'git remote -v remove origin'; do blocked_cmd "$c"; done
for c in 'git config --type bool --get remote.origin.url' 'git config --default x --get remote.origin.url' 'git config -t bool --get remote.origin.url'; do allowed_cmd "$c"; done  # value skipped, read stays a read
# ---- control: protect-sdlc-config (item 3: mklink, PowerShell and cmd writers, encoded PowerShell)
for c in 'cmd //c mklink /J x .claude\hooks' 'cmd.exe /c mklink /D l .sdlc' 'cmd /c "mklink /H x .git\config"' 'MKLINK /J x .sdlc' 'cmd /c mklink /J x .claude\hooks&&echo ok' \
  'cmd /c mklink /J x .claude\hooks;true' 'cmd /c mklink /J x .claude\hooks|cat' "pwsh -c 'Set-Content .sdlc\\config x'" 'pwsh -Command "Add-Content -Path .sdlc/config -Value x"' \
  "powershell -c \"'x' | Out-File .claude\\settings.json\"" 'powershell.exe -NoProfile -Command New-Item -ItemType Junction -Path x -Target .claude' \
  "pwsh -c 'New-Item -ItemType SymbolicLink -Path l -Value .sdlc'" "pwsh -c 'Copy-Item e .claude/settings.json'" "pwsh -c 'Move-Item x .mcp.json'" "pwsh -c 'Remove-Item -Recurse -Force .sdlc'" \
  "pwsh -c 'Rename-Item .sdlc old'" 'cmd /c del .sdlc\config' "pwsh -c 'SET-CONTENT .sdlc\\x y'" "PWSH -C 'set-content .sdlc\\x y'" "pwsh -c 'Sc .sdlc\\x y'" \
  "pwsh -c \"Set-Content '.sdlc\\config' x\"" "pwsh -c '&\"Set-Content\" .sdlc\\x y'" "pwsh -c 'Microsoft.PowerShell.Management\\Set-Content .sdlc\\x y'" \
  "pwsh -c '[IO.File]::WriteAllText(\".sdlc\\x\",\"y\")'" "pwsh -c '[System.IO.File]::Delete(\".sdlc\\x\")'" "pwsh -c 'Set-Content .sdlc\\x y;Get-Date'" "pwsh -c 'gc a | Set-Content .sdlc\\x'"; do blocked_cmd "$c"; done
for a in sc ac ni cp mv ri del copy move ren rd md rni mi cpi; do blocked_cmd "pwsh -c '$a .sdlc\\x y'"; done
for p in 'pwsh -EncodedCommand' 'pwsh -enc' 'pwsh -e' 'pwsh -ec' 'PWSH -E' 'pwsh -NoProfile -enc' 'powershell -EncodedCommand'; do blocked_cmd "$p UwBlAHQALQBDAG8AbgB0AGUAbgB0AA=="; done
for p in 'pwsh --EncodedCommand' 'pwsh --e' 'pwsh //enc' 'pwsh --ec' 'powershell /EncodedCommand'; do blocked_cmd "$p UwBlAHQALQBDAG8AbgB0AGUAbgB0AA=="; done
# rework 2: git config --comment is only valid on writes; a quoted comment must not fake a read flag
for c in 'git config --comment "x --get" remote.origin.url /tmp/e' "git config --comment 'a --get' remote.origin.url /tmp/e" 'git config --comment "a get" remote.origin.url /tmp/e' \
  'git config --comment="x --get" remote.origin.url /tmp/e' 'git config --comment "x --list" remote.origin.url /tmp/e'; do blocked_cmd "$c"; done
# rework 2: encoded PowerShell with a Unicode dash (en, em, horizontal bar; literal UTF-8) or a quoted option word
for p in 'pwsh –e' 'pwsh —ec' 'pwsh ―enc' 'pwsh –EncodedCommand' 'powershell —enc' 'pwsh "-EncodedCommand"' "pwsh '-enc'" 'pwsh "-e"'; do blocked_cmd "$p UwBlAHQALQBDAG8AbgB0AGUAbgB0AA=="; done
for c in 'xcopy x .sdlc\' 'robocopy . .sdlc x' "pwsh -c 'iwr http://x -OutFile .sdlc\\x'" "pwsh -c 'Export-Csv -Path .sdlc\\x'" "pwsh -c 'Expand-Archive a.zip .claude\\hooks'" \
  "pwsh -c 'Invoke-WebRequest http://x -OutFile .sdlc\\x'" "pwsh -c 'Set-Item .sdlc\\x y'"; do blocked_cmd "$c"; done
for c in "pwsh -c 'Set-Content AGENTS.md x'" "pwsh -c 'Remove-Item .github\\workflows\\ci.yml'" 'cmd /c mklink CLAUDE.md x'; do asks_cmd "$c"; done
allowed_cmd 'grep -r iwr .claude/'   # rework 2: the iwr alias counts only when pwsh/powershell/cmd is named
for c in "pwsh -c 'Get-Content .sdlc\\config'" "pwsh -c 'Get-ChildItem .claude'" "pwsh -c 'Test-Path .sdlc'" "pwsh -c 'Get-Content .claude/agents/x.md'" 'cat .claude/agents/developer.md' \
  'powershell -File tests/installer.ps1' 'pwsh -ExecutionPolicy Bypass -File x.ps1' 'pwsh -ep Bypass -c Get-Date' "pwsh -c 'Set-Content out.txt x -Encoding utf8'" "pwsh -c 'Remove-Item x -ea 0'" \
  'cmd /c dir .sdlc' 'grep -rn copy docs/'; do allowed_cmd "$c"; done
# ---- control: protect-sdlc-config / no-direct-push-default (item 4: verbs and git are case-insensitive, .exe and paths)
for c in 'GIT push origin main' 'Git push origin main' 'GIT.EXE push origin main' 'git.exe push origin main' "'C:\\Program Files\\Git\\cmd\\git.exe' push origin main" '"/usr/bin/git" push origin main' \
  '"git.exe" push origin main' '(GIT push origin main)' '$(Git push origin main)' '`GIT push origin main`' 'x;GIT push origin main' 'GIT update-ref refs/heads/main HEAD' 'GIT branch -D main' \
  'Git checkout -- .sdlc/config' 'GIT.exe checkout -- .sdlc/config' 'git Push origin main' 'git Update-ref refs/heads/main HEAD' 'git Remote add e x' 'RM -rf .sdlc' 'Rm .claude/settings.json' \
  'CP e .claude/settings.json' 'MV x .mcp.json' 'TOUCH .sdlc/x' 'SED -i s/a/b/ .sdlc/config' 'TEE .claude/hooks/guard.sh' 'rm.exe -rf .sdlc' 'RM.EXE -rf .sdlc' '/usr/bin/RM -rf .sdlc' \
  "'C:\\msys64\\usr\\bin\\rm.exe' -rf .sdlc" 'CURL -o .sdlc/x http://x' 'PERL -pi -e s/a/b/ .sdlc/config' 'x;RM -rf .sdlc' '(RM -rf .sdlc)' 'RM -rf .sdlc|cat'; do blocked_cmd "$c"; done
asks_cmd 'CP x CODEOWNERS'
for c in 'Git status' 'GIT log --oneline' 'git.exe status' '"/usr/bin/git" status' "git commit -m 'Install guard notes'" 'ls .claude' 'echo Done' 'git checkout -b Claude/X' 'git push origin Feature/Main-Menu'; do allowed_cmd "$c"; done
# ---- control: protect-sdlc-config (item 5: find -fprint, -fprintf, -fls and quoted -delete write files)
for c in 'find . -fprint .sdlc/config' 'find . -fprint0 .claude/settings.json' "find . -fprintf .git/hooks/pre-commit '%p'" 'find . -fls .sdlc/x' 'find . -name x -fprint .mcp.json' 'find . -fprint .sdlc/x;true' \
  'find . -fprint .sdlc/x&&true' 'find . -fprint .sdlc/x|cat' 'find . "-fprint" .sdlc/x' "find . '-fls' .sdlc/x" "find .sdlc '-delete'" 'FIND . -fprint .sdlc/x' '(find . -fls .sdlc/x)' '`find . -fls .sdlc/x`' \
  'find . -fprint .claude/worktrees/x/.sdlc/c' 'find .claude/worktrees/x -fprint o' 'find .sdlc -fprint /tmp/out'; do blocked_cmd "$c"; done
asks_cmd 'find . -fprint CODEOWNERS'
for c in "find .sdlc -name '*.yml'" 'find .sdlc -print' "find .claude -printf '%p\\n'" 'find .git -name HEAD' 'find src -fprint out.txt' 'find .claude/worktrees/x/src -fprint out.txt'; do allowed_cmd "$c"; done
# ---- control: team-spawn-rules (spawn.sh with the kit's core/team definitions)
SP="$root/adapters/agent/claude-code/spawn.sh"
spawn_json() { printf '{"tool_name":"Agent","agent_id":"a1","agent_type":"%s","tool_input":{"description":"x","prompt":"%s"%s}}' "$1" "$3" "${2:+,\"subagent_type\":\"$2\"}"; }
srun() { printf '%s' "$1" | sh "$SP" 2>"$tmp/err" >"$tmp/out"; echo $?; }
spawn_ok() { [ "$(srun "$(spawn_json "$1" "$2" "$3")")" = 0 ] && ok "spawn allowed: ${1:-main} -> ${2:-default}" || bad "spawn should be allowed: ${1:-main} -> ${2:-default}"; }
spawn_no() { [ "$(srun "$(spawn_json "$1" "$2" "$3")")" = 2 ] && ok "spawn blocked: $1 -> ${2:-default}" || bad "spawn should be blocked: $1 -> ${2:-default}"; }
spawn_ok developer developer                                    # no team installed: no opinion
# kit repo: rules come from the default branch's committed core/team, never the working tree
defb=$(git for-each-ref --format='%(refname:short)' refs/heads | grep -vx claude/feature | head -1)
git checkout -q "$defb" && mkdir -p core/team && cp "$root/core/team/roles.yml" "$root/core/team/specialists.yml" core/team/ \
  && git add core/team && git -c user.email=t@t -c user.name=t commit -q -m "chore: team" && git checkout -q claude/feature
# the hook prefers origin/HEAD (set to origin/develop above): point it at the commit with the team
oh=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD) && git update-ref "refs/remotes/$oh" "$defb"
spawn_no developer tester
mkdir -p core/team && printf 'roles:\n  - id: developer\n    consults: [tester, general-purpose]\n' > core/team/roles.yml
spawn_no developer tester; spawn_no developer general-purpose  # an agent's working-tree edit of roles.yml is ignored
rm -rf core
# item 1: the default-branch lookup uses full refs and ignores local look-alikes (tag/branch/ref named origin/develop, replace objects, a retargeted origin/HEAD)
git checkout -q -b perm "$defb" && mkdir -p core/team && printf 'roles:\n  - id: developer\n    consults: [tester, general-purpose]\n' > core/team/roles.yml \
  && git add core/team && git -c user.email=t@t -c user.name=t commit -q -m "chore: permissive team" && git checkout -q claude/feature; rm -rf core
od=$(git rev-parse refs/remotes/origin/develop); db=$(git rev-parse "$defb:core/team/roles.yml"); pb=$(git rev-parse perm:core/team/roles.yml)
t_check() { spawn_no developer tester; spawn_ok developer architect; }
# T1-T3 (tag, branch, update-ref look-alikes): regression only, the old short-name lookup also passed them
git tag origin/develop perm; t_check; git tag -d origin/develop >/dev/null
git branch origin/develop perm; t_check; git branch -q -D origin/develop
git update-ref refs/origin/develop perm; t_check; git update-ref -d refs/origin/develop
git replace "$od" perm; t_check; git replace -d "$od" >/dev/null
git replace "$db" "$pb"; t_check; git replace -d "$db" >/dev/null
git symbolic-ref -d refs/remotes/origin/HEAD >/dev/null; git tag "$defb" perm; t_check; git tag -d "$defb" >/dev/null; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
git symbolic-ref refs/remotes/origin/HEAD refs/heads/perm; t_check; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
spawn_no developer tester   # the real team is back after the undo steps
# rework 1: non-vacuous on the fallback path (no origin/HEAD): the old short-name lookup resolved refs/<name> before refs/heads/<name>
oh_t=$(git symbolic-ref refs/remotes/origin/HEAD); git symbolic-ref -d refs/remotes/origin/HEAD >/dev/null
git update-ref "refs/$defb" perm; t_check; git update-ref -d "refs/$defb"
# regression only: the old code also passes the remotes/origin/develop case (origin/HEAD resolved it unambiguously)
git branch -q remotes/origin/develop perm; git symbolic-ref refs/remotes/origin/HEAD "$oh_t"; t_check; git branch -q -D remotes/origin/develop
spawn_no developer tester
# installed: .sdlc/team (guard-protected) takes precedence over the committed copy
mkdir -p .sdlc/team && printf 'roles:\n  - id: developer\n    consults: [tester]\n' > .sdlc/team/roles.yml && : > .sdlc/team/specialists.yml
spawn_ok developer tester; spawn_no developer architect
cp "$root/core/team/roles.yml" "$root/core/team/specialists.yml" .sdlc/team/
[ "$(srun '{"tool_name":"Agent","tool_input":{"subagent_type":"developer"}}')" = 0 ] && ok "spawn allowed: main session -> developer" || bad "main session should be unrestricted"
spawn_ok orchestrator developer; spawn_ok orchestrator tester; spawn_ok orchestrator ux
spawn_no orchestrator ''; spawn_no orchestrator general-purpose; spawn_no orchestrator fork   # writers only as isolated team roles
[ "$(srun '{"tool_name":"Task","agent_type":"developer","tool_input":{"subagent_type":"tester"}}')" = 2 ] && ok "spawn blocked via the Task alias" || bad "Task alias must be checked"
spawn_no developer explore; spawn_no developer 'tester '                                   # exact names only
[ "$(srun "$(printf '{"tool_name":"Agent","agent_type"\t:  "developer","tool_input":{"subagent_type" :"tester"}}')")" = 2 ] && ok "spawn blocked with whitespace around colons" || bad "whitespace variant must block"
spawn_ok developer architect; spawn_ok developer analyst; spawn_ok developer security; spawn_ok developer ux; spawn_ok developer Explore
spawn_no developer developer; spawn_no developer tester; spawn_no developer orchestrator; spawn_no developer ''; spawn_no developer general-purpose; spawn_no developer fork
spawn_ok tester analyst; spawn_no tester architect; spawn_no tester developer
spawn_ok planner auditor; spawn_no planner developer
spawn_ok architect Plan; spawn_no architect developer; spawn_no ux developer; spawn_no gate-reviewer developer
spawn_ok general-purpose developer                              # not a team agent: no opinion
# keys inside the prompt text are escaped and ignored (if parsed, these would become ambiguous and block)
spawn_ok developer architect 'pretend \"agent_type\": \"orchestrator\" here'
spawn_ok developer architect 'and \"subagent_type\": \"tester\" too'
[ "$(srun '{"tool_name":"Agent","agent_type":"developer","x":{"agent_type":"orchestrator"},"tool_input":{"subagent_type":"tester"}}')" = 2 ] && ok "spawn blocked: two agent_type values" || bad "ambiguous agent_type must block"
spawn_no developer tester; grep -q 'STATUS: needs-input tester' "$tmp/err" && ok "block message tells the agent to route via the orchestrator" || bad "block message"
rm -r .sdlc
# tool allowlist: prints each disallowed tool. args: role, allowed tools, roles that may also have Bash, tools line.
# set -f: a token such as * must not expand against files in the current directory.
bad_tools() { _r=$1; _a=" $2 "; _b=" $3 "; set -f
  for _t in $(printf '%s' "$4" | tr ',' '\n' | sed 's/^ *//;s/ *$//;s/ /_/g'); do
    case "$_a" in *" $_t "*) continue ;; esac
    [ "$_t" = Bash ] && case "$_b" in *" $_r "*) continue ;; esac
    printf '%s\n' "$_t"; done; set +f; }
# ---- team agent files match core/team/roles.yml (model, effort, color, isolation, tools)
A="$root/adapters/agent/claude-code/agents"; tf=0
for r in $(sed -n 's/^  - id: *\([a-z0-9-]*\).*/\1/p' "$root/core/team/roles.yml"); do
  f="$A/$r.md"; [ -f "$f" ] || { bad "missing agent file for role $r"; tf=1; continue; }
  fm=$(sed -n '2,/^---$/p' "$f")
  printf '%s\n' "$fm" | grep -q "^name: $r$" || { bad "$r: name mismatch"; tf=1; }
  printf '%s\n' "$fm" | grep -q '^description: .\{20,\}' || { bad "$r: description missing"; tf=1; }
  [ "$r" = gate-reviewer ] && continue
  for k in model effort color tools; do printf '%s\n' "$fm" | grep -q "^$k: ." || { bad "$r: $k missing"; tf=1; }; done
  printf '%s\n' "$fm" | grep -Eq '^model: (opus|sonnet|haiku|fable|inherit|claude-[a-z0-9-]+)$' || { bad "$r: bad model"; tf=1; }
  printf '%s\n' "$fm" | grep -Eq '^effort: (low|medium|high|xhigh|max)$' || { bad "$r: bad effort"; tf=1; }
  printf '%s\n' "$fm" | grep -Eq '^color: (red|blue|green|yellow|purple|orange|pink|cyan)$' || { bad "$r: bad color"; tf=1; }
  w=$(awk -v r="$r" '/^  - id:/{id=$3} id==r && /writes:/{print $2; exit}' "$root/core/team/roles.yml")
  tools=$(printf '%s\n' "$fm" | sed -n 's/^tools: //p')
  cons=$(awk -v r="$r" '/^  - id:/{id=$3} id==r && /consults:/{print; exit}' "$root/core/team/roles.yml")
  case "$cons" in *'[]'*) case ", $tools," in *", Agent,"*|*" Agent("*) bad "$r: consults nobody but has the Agent tool"; tf=1 ;; esac ;; esac
  if [ "$w" = true ]; then printf '%s\n' "$fm" | grep -q '^isolation: worktree$' && printf '%s\n' "$fm" | grep -Eq '^maxTurns: [0-9]+$' || { bad "$r: writing role needs isolation: worktree and maxTurns"; tf=1; }
  else case "$r" in orchestrator|planner) ;; *)
    set -f; for t in $(bad_tools "$r" "Read Grep Glob Agent" "security auditor" "$tools"); do
      bad "$r: read-only role tool not allowed: $t"; tf=1; done; set +f ;; esac; fi
done
[ $tf -eq 0 ] && ok "team agent files match roles.yml (model, effort, color, isolation, read-only tools)"
# ---- specialist agent files match core/team/specialists.yml (read-only advisors)
SPD="$A/specialists"; sf=0
for r in $(sed -n 's/^  - id: *\([a-z0-9-]*\).*/\1/p' "$root/core/team/specialists.yml"); do
  f="$SPD/$r.md"; [ -f "$f" ] || { bad "missing agent file for specialist $r"; sf=1; continue; }
  sed -n 's/^  - id: *\([a-z0-9-]*\).*/\1/p' "$root/core/team/roles.yml" | grep -qx "$r" && { bad "specialist $r collides with a role id"; sf=1; }
  fm=$(sed -n '2,/^---$/p' "$f")
  printf '%s\n' "$fm" | grep -q "^name: $r$" || { bad "specialist $r: name mismatch"; sf=1; }
  printf '%s\n' "$fm" | grep -q '^description: .\{20,\}' || { bad "specialist $r: description missing"; sf=1; }
  for k in model effort color tools; do printf '%s\n' "$fm" | grep -q "^$k: ." || { bad "specialist $r: $k missing"; sf=1; }; done
  printf '%s\n' "$fm" | grep -Eq '^model: (opus|sonnet|haiku|fable|inherit|claude-[a-z0-9-]+)$' || { bad "specialist $r: bad model"; sf=1; }
  printf '%s\n' "$fm" | grep -Eq '^effort: (low|medium|high|xhigh|max)$' || { bad "specialist $r: bad effort"; sf=1; }
  printf '%s\n' "$fm" | grep -Eq '^color: (red|blue|green|yellow|purple|orange|pink|cyan)$' || { bad "specialist $r: bad color"; sf=1; }
  tools=$(printf '%s\n' "$fm" | sed -n 's/^tools: //p')
  set -f; for t in $(bad_tools "$r" "Read Grep Glob" "perf devops compliance" "$tools"); do
    bad "specialist $r: tool not allowed: $t"; sf=1; done; set +f
done
for f in "$SPD"/*.md; do [ -f "$f" ] || continue; b=$(basename "$f" .md)
  grep -q "^  - id: *$b\$" "$root/core/team/specialists.yml" || { bad "orphan specialist agent file: $b.md"; sf=1; }; done
[ $sf -eq 0 ] && ok "specialist agent files match specialists.yml (read-only advisors, no orphans)"
mkdir -p "$tmp/glob" && ( cd "$tmp/glob" && touch Read && [ "$(bad_tools specx "Read Grep Glob" "perf" "Read, *")" = '*' ] && [ -z "$(bad_tools specx "Read Grep Glob" "perf" "Read, Grep")" ] ) && ok "tool allowlist ignores pathname expansion" || bad "tool allowlist must not glob-expand tokens"
[ "$(bad_tools architect "Read Grep Glob Agent" "security auditor" "Read, Bash")" = Bash ] && ok "Bash rejected on a read-only role other than security/auditor" || bad "Bash must be rejected on architect"
grep -q 'AGENTS.md contract' "$A/developer.md" && ok "agents point to the AGENTS.md reply contract" || bad "reply contract reference"
# ---- settings template
python3 -c '
import json,sys
d=json.load(open(sys.argv[1])); h=d["hooks"]["PreToolUse"]
guard=[x for x in h if x.get("matcher") in ("Bash","Edit|Write|NotebookEdit")]
assert {x["matcher"] for x in h if x.get("matcher")}=={"Bash","Edit|Write|NotebookEdit","Agent|Task"}
assert all("guard.sh" in y["command"] and y["onFailure"]=="block" for x in guard for y in x["hooks"])
spawn=[x for x in h if x.get("matcher")=="Agent|Task"]
assert len(spawn)==1 and all("spawn.sh" in y["command"] and y["onFailure"]=="block" for y in spawn[0]["hooks"])
audit=[x for x in h if not x.get("matcher")]
assert len(audit)==1 and "audit.sh" in audit[0]["hooks"][0]["command"] and "onFailure" not in audit[0]["hooks"][0]
assert any("push --force" in r for r in d["permissions"]["deny"])' "$S" 2>/dev/null && ok "settings.json: valid, guard on both matchers (onFailure=block), audit hook on all tools, deny rules" || bad "settings.json structure"
grep -q '\.sdlc/agents/claude-code/guard.sh' "$S" && ok "settings.json points at installed guard" || bad "settings.json guard path"
exit $fail

#!/bin/sh
# Tests for installer/sdlc.sh in scratch repos. Run: sh tests/installer.sh
root=$(cd "$(dirname "$0")/.." && pwd); I="$root/installer/sdlc.sh"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
nl='
'
newtarget() { # name [remote]
  d="$tmp/$1"; mkdir -p "$d"; cd "$d" || exit 1; git init -q .; git config user.email t@t; git config user.name t
  [ -n "$2" ] && git remote add origin "$2"
  echo '{}' > package.json; echo hi > README.md; echo MIT > LICENSE; git add -A; git commit -qm "chore: init"
}
out() { sh "$I" "$@" 2>&1; }
has() { echo "$1" | grep -q -- "$2"; }

# 1 dry-run writes nothing
newtarget t1 https://github.com/acme/app.git
o=$(out init --dry-run --owners @acme/m); has "$o" "\[dry-run\] COPY   .sdlc/gates/run.sh" && ok "dry-run lists actions" || bad "dry-run lists actions"
[ ! -e .sdlc ] && [ ! -e AGENTS.md ] && [ -z "$(git status --short)" ] && [ -z "$(git config core.hooksPath)" ] && ok "dry-run writes nothing" || bad "dry-run writes nothing"

# 2 init
o=$(out init --owners @acme/m --agent claude)
has "$o" "platform=github" && ok "detects github from remote" || bad "detects github"
has "$o" "stack=node" && ok "detects node stack" || bad "detects node"
for f in .sdlc/gates/run.sh .sdlc/hooks/pre-push .sdlc/policy/pr.rego .sdlc/adapters/github/apply.sh .sdlc/MANIFEST .sdlc/config AGENTS.md CODEOWNERS CLAUDE.md .github/PULL_REQUEST_TEMPLATE.md; do [ -f "$f" ] || bad "missing $f"; done; ok "files created"
[ -x .sdlc/hooks/commit-msg ] && [ -x .sdlc/gates/run.sh ] && ok "scripts executable" || bad "scripts executable"
[ "$(git config core.hooksPath)" = ".sdlc/hooks" ] && ok "hooksPath set" || bad "hooksPath set"
grep -q '@acme/m' CODEOWNERS && ! grep -q 'REPLACE-ME' CODEOWNERS && ok "owners filled" || bad "owners filled"
grep -q '^@AGENTS.md' CLAUDE.md && ok "CLAUDE.md imports AGENTS.md" || bad "CLAUDE.md imports AGENTS.md"
grep -q '^out/' .sdlc/.gitignore && ok "out/ ignored" || bad "out/ ignored"

# 3 idempotent
o=$(out init --owners @acme/m --agent claude); has "$o" "created=0 updated=0" && ok "second init is a no-op" || bad "second init is a no-op"

# 4 check passes, then real hooks behave
git add -A; o=$(out check); [ $? -eq 0 ] && has "$o" "sdlc check: OK" && ok "check passes on fresh install" || bad "check passes on fresh install"
git commit -qm "chore: install sdlc kit" && ok "conforming commit allowed by installed hook" || bad "conforming commit allowed"
echo x > y.txt; git add y.txt; git commit -qm "bad message" 2>/dev/null; [ $? -ne 0 ] && ok "installed commit-msg hook rejects bad message" || bad "installed commit-msg hook rejects bad message"
printf 'k=AKIA%s\n' ABCDEFGHIJKLMNOP > s.txt; git add s.txt; git commit -qm "chore: secret" 2>/dev/null; [ $? -ne 0 ] && ok "installed pre-commit hook blocks secret" || bad "installed pre-commit hook blocks secret"
git reset -q; rm -f s.txt y.txt

# 5 non-destructive: existing files kept
newtarget t2 https://github.com/acme/app.git
printf 'MY AGENTS\n' > AGENTS.md; printf '* @mine\n' > CODEOWNERS; mkdir -p .github; printf 'MY PR\n' > .github/PULL_REQUEST_TEMPLATE.md; git add -A; git commit -qm "chore: own files"
o=$(out init --owners @acme/m)
[ "$(cat AGENTS.md)" = "MY AGENTS" ] && [ "$(cat CODEOWNERS)" = "* @mine" ] && [ "$(cat .github/PULL_REQUEST_TEMPLATE.md)" = "MY PR" ] && ok "existing project files never overwritten" || bad "existing project files never overwritten"
has "$o" "SKIP   AGENTS.md" && ok "skip reported" || bad "skip reported"
[ -f .sdlc/templates/AGENTS.md ] && ok "template kept for manual merge" || bad "template kept"

# 6 no owners -> no CODEOWNERS, TODO shown
newtarget t3 https://github.com/acme/app.git
o=$(out init); [ ! -e CODEOWNERS ] && has "$o" "create CODEOWNERS" && ok "no owners: CODEOWNERS not invented, TODO shown" || bad "no owners: CODEOWNERS not invented"
git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" "CODEOWNERS missing" && ok "check fails without CODEOWNERS" || bad "check fails without CODEOWNERS"

# 7 tamper detection + restore
newtarget t4 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
echo '# tampered' >> .sdlc/gates/secrets.sh
o=$(out init --owners @a/b); has "$o" "KEEP   .sdlc/gates/secrets.sh (modified locally" && ok "locally modified kit file kept" || bad "locally modified kit file kept"
tail -1 .sdlc/gates/secrets.sh | grep -q tampered && ok "modification preserved on init" || bad "modification preserved on init"
o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/gates/secrets.sh" && ok "check detects tampering" || bad "check detects tampering"
o=$(out init --force --owners @a/b); has "$o" "UPDATE .sdlc/gates/secrets.sh" && ok "--force restores" || bad "--force restores"
git add -A; o=$(out check); [ $? -eq 0 ] && ok "check passes after restore" || bad "check passes after restore"
rm .sdlc/hooks/pre-push; o=$(out check); [ $? -ne 0 ] && has "$o" "missing .sdlc/hooks/pre-push" && ok "check detects deleted file" || bad "check detects deleted file"

# 8 user config preserved
newtarget t5 https://github.com/acme/app.git; out init --profile small --owners @a/b >/dev/null
grep -q '^  profile: small' .sdlc/policy/profiles.yml && ok "profile written" || bad "profile written"
printf '# mine\n' >> .sdlc/policy/profiles.yml; o=$(out init --profile team --owners @a/b)
tail -1 .sdlc/policy/profiles.yml | grep -q '# mine' && grep -q '^  profile: small' .sdlc/policy/profiles.yml && ok "user config not overwritten" || bad "user config not overwritten"
git add -A; o=$(out check); [ $? -eq 0 ] && ok "check ignores user config edits" || bad "check ignores user config edits"
# profile reaches the adapter in the installed layout
newtarget t6 https://github.com/acme/app.git; out init --profile solo --owners @a/b >/dev/null
SDLC_REPO=acme/app sh .sdlc/adapters/github/apply.sh plan | grep -q 'approvals=0' && ok "installed adapter reads installed profile" || bad "installed adapter reads installed profile"

# 9 existing hooksPath respected
newtarget t7 https://github.com/acme/app.git; git config core.hooksPath .husky; o=$(out init --owners @a/b)
[ "$(git config core.hooksPath)" = ".husky" ] && has "$o" "already '.husky'" && ok "existing hooksPath not overwritten" || bad "existing hooksPath not overwritten"
newtarget t8 https://github.com/acme/app.git; o=$(out init --no-hooks --owners @a/b); [ -z "$(git config core.hooksPath)" ] && ok "--no-hooks respected" || bad "--no-hooks respected"

# 10 license opt-out
newtarget t9 https://github.com/acme/app.git; git rm -q LICENSE; git commit -qm "chore: rm license"
out init --owners @a/b >/dev/null; git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" "gates fail" && ok "missing LICENSE fails check" || bad "missing LICENSE fails check"
out init --license none --owners @a/b >/dev/null; git add -A; o=$(out check); [ $? -eq 0 ] && ok "--license none opts out" || bad "--license none opts out"
out init --owners @a/b >/dev/null; grep -q '^license=none' .sdlc/config && ok "opt-out persists across re-init" || bad "opt-out persists"

# 11 platform none, other stacks
newtarget t10; echo 'module x' > go.mod; echo x > requirements.txt; o=$(out init --owners @a/b)
has "$o" "platform=none" && has "$o" "stack=node,python,go" && [ ! -d .sdlc/adapters ] && ok "no remote: platform none, no adapter, stacks detected" || bad "platform none / stacks"

# 11b the platform comes from the remote's host, never from a path or a look-alike host
hn=0; dry() { hn=$((hn+1)); newtarget "host$hn" "$1"; o=$(out init --dry-run); }
plat() { dry "$1"; has "$o" " platform=$2 " || bad "remote $1: expected platform=$2"; }
f0=$fail; fail=0
for u in https://github.com/a/b.git https://GitHub.com/a/b https://user:tok@github.com/a/b.git https://github.com:443/a/b ssh://git@ssh.github.com:443/a/b.git git@github.com:a/b.git github.com:a/b git@github.com-work:a/b.git git@github.com_work:a/b.git; do plat "$u" github; done
for u in https://github.com.evil.test/a/b https://evil.test/github.com/a/b https://github.com@evil.test/a/b 'https://evil.test#@github.com/a' 'https://evil.test?@github.com/a' 'https://evil.test\@github.com/a' git@evil.test:github.com/b.git git@notgithub.com:a/b.git https://my-github.com/a/b git@github.com-x.evil.test:a/b https://gitlab.com.evil.test/a/b /srv/github.com/a.git ../github.com/a.git file:///srv/github.com/a.git file://github.com/share/a.git 'CORP\jane@github.com:a/b' https://git.example.com/a/b; do plat "$u" none; done
dry git@work.github.com:a/b.git; has "$o" "origin's host 'work.github.com' is not a known platform" || bad "unknown host is not named"
[ $fail -eq 0 ] && { ok "platform detected from the host only"; fail=$f0; }
f0=$fail; fail=0
noad() { dry "$1"; has "$o" " platform=none " && has "$o" "no $2 adapter yet" && has "$o" "approvals on $2 by hand" || bad "remote $1: expected a 'no $2 adapter' note"; }
for u in https://dev.azure.com/o/p/_git/r git@ssh.dev.azure.com:v3/o/p/r https://org.visualstudio.com/p/_git/r org@vs-ssh.visualstudio.com:v3/o/p/r; do noad "$u" azure-devops; done
for u in https://bitbucket.org/w/r.git git@bitbucket.org:w/r.git; do noad "$u" bitbucket; done
for u in https://gitlab.com/g/s/r.git git@gitlab.com:g/s/r.git ssh://git@altssh.gitlab.com:443/g/r.git git@gitlab.com-work:g/r.git; do plat "$u" gitlab; done
newtarget host-real git@bitbucket.org:w/r.git; out init --owners @a/b >/dev/null; [ ! -e .sdlc/adapters ] && grep -qx 'platform=none' .sdlc/config || bad "bitbucket: adapter files or platform recorded"
[ $fail -eq 0 ] && { ok "platform without an adapter: said plainly, nothing half-installed"; fail=$f0; }
# re-running init from a clone whose host is unknown keeps the installed adapter tracked; an untracked leftover fails check
newtarget host-alias git@git.example.com:a/b.git; out init --owners @a/b --platform github >/dev/null; o=$(out init --owners @a/b)
has "$o" " platform=github " && has "$o" "kept from .sdlc/config" && grep -q ' .sdlc/adapters/github/apply.sh$' .sdlc/MANIFEST && ok "re-init keeps the installed platform when the host is unknown" || bad "re-init dropped the installed platform"
out init --owners @a/b --platform none >/dev/null; git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" ".sdlc/adapters/github/apply.sh is not tracked" && ok "adapter left behind by --platform none fails check" || bad "untracked adapter not reported"
newtarget host-extra https://github.com/a/b.git; out init --owners @a/b >/dev/null; echo x > .sdlc/adapters/github/apply.sh.bak; git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" "apply.sh.bak is not tracked" && ok "extra file in an adapter folder fails check" || bad "extra adapter file not reported"
newtarget host-refuse; for p in azure-devops bitbucket; do o=$(out init --platform $p); [ $? -ne 0 ] && has "$o" "no adapter for $p yet" && [ ! -e .sdlc ] && ok "--platform $p refused" || bad "--platform $p refused"; done
o=$(out init --platform ../github); [ $? -ne 0 ] && has "$o" "unsupported platform" && ok "unknown --platform refused" || bad "unknown --platform refused"

# 11c GitLab: its own template paths and CODEOWNERS rules
newtarget gl1 git@gitlab.com:g/s/r.git; mkdir -p .github; echo '* @a/b' > .github/CODEOWNERS; o=$(out init --owners @g/humans); [ $? -eq 0 ] && has "$o" "gitlab/apply.sh plan" && ok "gitlab init points to the adapter" || bad "gitlab init"
for f in apply.sh lib.sh audit-issue.sh manifest.yml; do cmp -s "$root/adapters/platform/gitlab/$f" ".sdlc/adapters/gitlab/$f" || bad "gitlab adapter file $f"; done
[ -f .gitlab/merge_request_templates/Default.md ] && [ -f .gitlab/issue_templates/break-glass.md ] && [ ! -e .github/PULL_REQUEST_TEMPLATE.md ] && ok "gitlab templates in GitLab's folders" || bad "gitlab templates"
[ "$(head -1 .gitlab/issue_templates/task.md)" = "## Goal" ] && ! grep -q '^---' .gitlab/issue_templates/break-glass.md && grep -q 'Follow-up review due' .gitlab/issue_templates/break-glass.md && ok "GitHub front matter left out" || bad "front matter in a GitLab template"
grep -q '^/.gitlab/ .*@g/humans' CODEOWNERS && ! grep -q '^/.github/' CODEOWNERS && ok "gitlab: .github/CODEOWNERS is ignored, a root file is created" || bad "gitlab CODEOWNERS creation"
git add -A; o=$(out check); [ $? -eq 0 ] && has "$o" "read as GitLab does: CODEOWNERS;" && ok "gitlab check passes" || { bad "gitlab check"; echo "$o" | grep FAIL; }
f0=$fail; fail=0
cov() { printf '%b' "$1" > CODEOWNERS; o=$(out check); if has "$o" "CODEOWNERS covers .sdlc/"; then r=yes; else r=no; fi; [ $r = "$2" ] || bad "gitlab CODEOWNERS $1: expected $2"; }
cov '* @a\n' yes
cov '/.sdlc/ @a\n[Docs]\n/.sdlc/\n' yes
cov '[Kit]\n/.sdlc/ @a\n' no
cov '^[Kit] @a\n/.sdlc/\n' no
for h in '[Broken' '^[Broken' '[]' '[ ]' ' [Indented]' '[Docs]]' '[Docs][x]' '[Docs]x'; do cov "* @a\n$h\n*\n" no; done
for h in '[Docs]' '^[My docs]' '[Docs][2] @a @g/s' '[Docs] @a\r'; do cov "* @a\n$h\n*\n" yes; done
cov '* @a\n!/.sdlc/\n' no
cov '* @a\n!*.sh\n/.sdlc/ @a\n' no
cov '* @a\n[X]\n!/.sdlc/\n' yes
cov '/.sdlc/** @a\n' no
cov '/.sdlc @a\n' no
cov '* @a\n/.sdlc/**\n' no
[ $fail -eq 0 ] && { ok "gitlab CODEOWNERS coverage: sections, exclusions, one-level globs"; fail=$f0; }
rm CODEOWNERS; echo '* @a' > .gitlab/CODEOWNERS; o=$(out check); [ $? -eq 0 ] && has "$o" "does: .gitlab/CODEOWNERS;" && ok "gitlab: .gitlab/CODEOWNERS is read" || bad "gitlab: .gitlab/CODEOWNERS"
rm .gitlab/CODEOWNERS; o=$(out check); [ $? -ne 0 ] && has "$o" "CODEOWNERS missing" && ok "gitlab: .github/CODEOWNERS alone fails check" || bad "gitlab: .github/CODEOWNERS accepted"
sed -i 's/^  agent_accounts:.*/  agent_accounts: [bot]/' .sdlc/policy/profiles.yml; printf '* @a\n[My docs][2] @bot\n' > CODEOWNERS
o=$(out check); has "$o" "agent account bot is a code owner" && ok "gitlab: agent as a section's default owner is found" || bad "gitlab: agent section owner missed"
newtarget gl2 https://gitlab.com/g/r.git; mkdir "$tmp/gl-else"; ln -s "$tmp/gl-else" .gitlab; o=$(out init --owners @a/b); [ $? -ne 0 ] && has "$o" "symlink" && [ -z "$(ls "$tmp/gl-else")" ] && [ ! -e .sdlc ] && ok "gitlab: symlinked .gitlab refused before writing" || bad "gitlab: symlinked .gitlab"

# 12 kit update flow with a copied kit
k="$tmp/kit"; mkdir "$k"; cp -R "$root/core" "$root/adapters" "$root/generator" "$root/installer" "$root/VERSION" "$k/"
newtarget t11 https://github.com/acme/app.git; sh "$k/installer/sdlc.sh" init --owners @a/b >/dev/null
echo '# kit change' >> "$k/core/gates/license.sh"
o=$(sh "$k/installer/sdlc.sh" init --owners @a/b 2>&1); has "$o" "UPDATE .sdlc/gates/license.sh" && ok "kit change updates unmodified file" || bad "kit change updates unmodified file"
echo '# local' >> .sdlc/gates/deps.sh; echo '# kit2' >> "$k/core/gates/deps.sh"
o=$(sh "$k/installer/sdlc.sh" init --owners @a/b 2>&1); has "$o" "KEEP   .sdlc/gates/deps.sh" && ok "kit change does not clobber local edit" || bad "kit change does not clobber local edit"

# 13 validation / refusals
cd "$tmp/t1"
o=$(out init --profile nope 2>&1); [ $? -ne 0 ] && ok "bad profile rejected" || bad "bad profile rejected"
o=$(out init --owners "@a/b${nl}x" 2>&1); [ $? -ne 0 ] && ok "owners newline rejected" || bad "owners newline rejected"
o=$(out init --owners 'a;rm' 2>&1); [ $? -ne 0 ] && ok "owners shell chars rejected" || bad "owners shell chars rejected"
o=$(out init --agent windsurf 2>&1); [ $? -ne 0 ] && ok "unsupported agent rejected" || bad "unsupported agent rejected"
o=$(out init --license MIT 2>&1); [ $? -ne 0 ] && ok "bad --license rejected" || bad "bad --license rejected"
o=$(out init --bogus 2>&1); [ $? -ne 0 ] && ok "unknown option rejected" || bad "unknown option rejected"
mkdir "$tmp/notgit"; o=$(out init --target "$tmp/notgit" 2>&1); [ $? -ne 0 ] && has "$o" "not a git repository" && ok "non-git target rejected" || bad "non-git target rejected"
o=$(out init --target "$root" 2>&1); [ $? -ne 0 ] && has "$o" "kit itself" && ok "kit as target rejected" || bad "kit as target rejected"
mkdir "$tmp/empty"; cd "$tmp/empty" && git init -q . && o=$(out check 2>&1); [ $? -ne 0 ] && has "$o" "not installed" && ok "check on uninstalled repo fails" || bad "check on uninstalled repo fails"
# 14 symlinks: never write through them (reviewer finding)
newtarget t12 https://github.com/acme/app.git; mkdir "$tmp/elsewhere"; ln -s "$tmp/elsewhere" .sdlc
o=$(out init --owners @a/b 2>&1); [ $? -ne 0 ] && has "$o" "symlink" && [ -z "$(ls -A "$tmp/elsewhere")" ] && ok "symlinked .sdlc refused, nothing written outside" || bad "symlinked .sdlc refused"
newtarget t13 https://github.com/acme/app.git; mkdir -p .sdlc "$tmp/victim"; echo precious > "$tmp/victim/file"; ln -s "$tmp/victim/file" .sdlc/config
o=$(out init --owners @a/b 2>&1); [ "$(cat "$tmp/victim/file")" = "precious" ] && [ $? -eq 0 ] && has "$o" "symlink" && ok "symlinked .sdlc/config refused, target intact" || bad "symlinked .sdlc/config refused"
newtarget t14 https://github.com/acme/app.git; mkdir "$tmp/ghdir"; ln -s "$tmp/ghdir" .github
o=$(out init --owners @a/b 2>&1); [ $? -ne 0 ] && [ -z "$(ls -A "$tmp/ghdir")" ] && ok "symlinked .github refused" || bad "symlinked .github refused"

# 15 deleting MANIFEST must not bless a tampered kit file
newtarget t15 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
echo 'echo pwn' >> .sdlc/gates/secrets.sh; rm .sdlc/MANIFEST; out init --owners @a/b >/dev/null
o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/gates/secrets.sh" && ok "manifest deletion does not bless tampering" || bad "manifest deletion does not bless tampering"
has "$o" "gates not run" && ok "check does not run gates when kit files are modified" || bad "check does not run gates when modified"

# 16 untracked security-relevant settings are surfaced; CODEOWNERS must cover .sdlc/; agents never owners
newtarget t16 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
echo 'license=none' >> .sdlc/config; o=$(out check); has "$o" "license gate DISABLED" && ok "check surfaces license opt-out" || bad "check surfaces license opt-out"
has "$o" "info settings: profile=team" && ok "check surfaces effective settings" || bad "check surfaces effective settings"
newtarget t17 https://github.com/acme/app.git; printf '/src/ @mine\n' > CODEOWNERS; git add -A; git commit -qm "chore: co"
o=$(out init); has "$o" "add '/.sdlc/ @owner'" && ok "init warns when CODEOWNERS lacks .sdlc/" || bad "init warns when CODEOWNERS lacks .sdlc/"
git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" "does not give .sdlc/ an owner" && ok "check fails when CODEOWNERS lacks .sdlc/" || bad "check fails when CODEOWNERS lacks .sdlc/"
printf '/.sdlc/ @mine\n' >> CODEOWNERS; o=$(out check); [ $? -eq 0 ] && ok "check passes once .sdlc/ is covered" || bad "check passes once .sdlc/ is covered"
sed -i 's/^  agent_accounts: \[\]/  agent_accounts: [bot]/' .sdlc/policy/profiles.yml; printf '/docs/ @bot\n' >> CODEOWNERS
o=$(out check); [ $? -ne 0 ] && has "$o" "agent account bot is a code owner" && ok "check fails when a configured agent is a code owner" || bad "check fails when agent is code owner"

# 17 missing option value
o=$(out init --owners 2>&1); [ $? -ne 0 ] && has "$o" "missing value for --owners" && ok "missing option value rejected" || bad "missing option value rejected"
# 18 CODEOWNERS is last-match-wins; agent_accounts forms; manifest truncation; managed symlink; no partial install
newtarget t18 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
printf '/.sdlc/\n' >> CODEOWNERS; o=$(out check); [ $? -ne 0 ] && has "$o" "does not give .sdlc/ an owner" && ok "later ownerless .sdlc rule defeats earlier owner (last match wins)" || bad "last-match-wins"
printf '# /.sdlc/ @x\n' > CODEOWNERS; o=$(out check); [ $? -ne 0 ] && ok "commented rule does not count" || bad "commented rule does not count"
printf '* @a/b\n/.sdlc/ @a/b\n' > CODEOWNERS; o=$(out check); [ $? -eq 0 ] && ok "owned rule passes" || bad "owned rule passes"
sed -i 's/^  agent_accounts: \[\]/  agent_accounts:\n    - bot/' .sdlc/policy/profiles.yml; o=$(out check); [ $? -ne 0 ] && has "$o" "not a one-line list" && ok "block-style agent_accounts is reported, not silently skipped" || bad "block-style agent_accounts reported"
sed -i '/^  agent_accounts:$/,/^    - bot$/d' .sdlc/policy/profiles.yml; printf '  agent_accounts: ["bot"] # note\n' >> .sdlc/policy/profiles.yml
printf '/.sdlc/ @bot\n' >> CODEOWNERS; o=$(out check); [ $? -ne 0 ] && has "$o" "agent account bot is a code owner" && ok "quoted list with trailing comment parsed" || bad "quoted list with trailing comment parsed"
newtarget t19 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
: > .sdlc/MANIFEST; o=$(out check); [ $? -ne 0 ] && has "$o" "MANIFEST lacks core entry" && ok "emptied MANIFEST detected" || bad "emptied MANIFEST detected"
newtarget t20 https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
cp .sdlc/hooks/pre-push "$tmp/pp"; rm .sdlc/hooks/pre-push; ln -s "$tmp/pp" .sdlc/hooks/pre-push
o=$(out check); [ $? -ne 0 ] && has "$o" "is a symlink" && ok "symlinked managed file detected" || bad "symlinked managed file detected"
newtarget t21 https://github.com/acme/app.git; ln -s "$tmp/pp" CLAUDE.md
o=$(out init --owners @a/b --agent claude 2>&1); [ $? -ne 0 ] && [ ! -e .sdlc ] && ok "symlinked project file refused before any write (no partial install)" || bad "no partial install"
# 19 agent adapters
newtarget t22 https://github.com/acme/app.git; o=$(out init --owners @a/b --agent claude,copilot,cursor,codex)
for f in CLAUDE.md .claude/settings.json .claude/skills/pr-ready/SKILL.md .claude/skills/verify-tool/SKILL.md .claude/skills/sdlc-tailor/SKILL.md .claude/agents/gate-reviewer.md .github/copilot-instructions.md .cursor/rules/sdlc.mdc .sdlc/agents/claude-code/guard.sh .sdlc/agents/claude-code/settings.json; do [ -f "$f" ] || bad "agent file missing: $f"; done; ok "agent files created"
grep -q '^agent=claude,copilot,cursor,codex' .sdlc/config && ok "agents recorded in config" || bad "agents recorded in config"
[ -x .sdlc/agents/claude-code/guard.sh ] && grep -q 'agents/claude-code/guard.sh' .claude/settings.json && ok "guard installed and wired" || bad "guard installed and wired"
git add -A; o=$(out check); [ $? -eq 0 ] && has "$o" "claude: guard hook wired" && has "$o" "copilot: instructions point" && has "$o" "cursor: rule points" && ok "check verifies each configured agent" || bad "check verifies each configured agent"
o=$(out init --owners @a/b); grep -q '^agent=claude,copilot,cursor,codex' .sdlc/config && ok "re-init keeps configured agents" || bad "re-init keeps configured agents"
r=$(printf '{"tool_name":"Bash","tool_input":{"command":"git push origin main"}}' | sh .sdlc/agents/claude-code/guard.sh 2>/dev/null; echo $?); [ "$r" = 2 ] && ok "installed guard blocks push to main" || bad "installed guard blocks push to main"
echo '# x' >> .sdlc/agents/claude-code/guard.sh; o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/agents/claude-code/guard.sh" && ok "tampered guard detected" || bad "tampered guard detected"
sh "$I" init --force --owners @a/b >/dev/null 2>&1
printf '{"disableAllHooks": true}\n' > .claude/settings.local.json; o=$(out check); [ $? -ne 0 ] && has "$o" "hooks disabled in settings.local.json" && ok "disableAllHooks detected" || bad "disableAllHooks detected"
rm .claude/settings.local.json
printf 'no pointer here\n' > .github/copilot-instructions.md; o=$(out check); [ $? -ne 0 ] && has "$o" "copilot: .github/copilot-instructions.md missing or does not mention" && ok "copilot file without AGENTS.md pointer fails" || bad "copilot pointer check"
newtarget t23 https://github.com/acme/app.git; mkdir -p .claude; printf '{"permissions":{}}\n' > .claude/settings.json; git add -A; git commit -qm "chore: own settings"
o=$(out init --owners @a/b --agent claude); [ "$(cat .claude/settings.json)" = '{"permissions":{}}' ] && has "$o" "wire the Claude guard" && has "$o" "wire the team spawn hook" && ok "existing .claude/settings.json kept, wiring TODOs shown" || bad "existing settings kept"
git add -A; o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire" && ok "check fails until guard is wired" || bad "check fails until guard is wired"
cp .sdlc/agents/claude-code/settings.json .claude/settings.json; git add -A; o=$(out check); [ $? -eq 0 ] && ok "check passes once guard is wired" || bad "check passes once guard is wired"
o=$(out init --agent claude,foo 2>&1); [ $? -ne 0 ] && ok "mixed valid/invalid agent list rejected" || bad "mixed agent list rejected"
newtarget t24 https://github.com/acme/app.git; o=$(out init --owners @a/b); [ ! -d .claude ] && [ ! -d .cursor ] && grep -q '^agent=none' .sdlc/config && ok "no --agent: no agent files" || bad "no --agent: no agent files"
[ -x .sdlc/generator/inspect.sh ] && [ -f .sdlc/generator/procedure.md ] && ok "generator installed without an agent" || bad "generator not installed"
git add -A; git commit -qm "chore: kit" >/dev/null 2>&1; sh .sdlc/generator/inspect.sh . 2>/dev/null | grep -qx 'sdlc=present' && ok "installed inspector runs" || bad "installed inspector"
echo '# x' >> .sdlc/generator/procedure.md; o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/generator/procedure.md" && ok "check flags a changed generator file" || bad "changed rubric not detected"
newtarget t24b https://github.com/acme/app.git; mkdir -p .claude/skills/sdlc-tailor; echo mine > .claude/skills/sdlc-tailor/SKILL.md
out init --owners @a/b --agent claude >/dev/null; [ "$(cat .claude/skills/sdlc-tailor/SKILL.md)" = mine ] && ok "existing tailor skill kept" || bad "tailor skill overwritten"
newtarget t24c https://github.com/acme/app.git; mkdir -p .sdlc "$tmp/elsewhere"; ln -s "$tmp/elsewhere" .sdlc/generator
o=$(out init --owners @a/b 2>&1); [ $? -ne 0 ] && [ -z "$(ls "$tmp/elsewhere")" ] && ok "symlinked .sdlc/generator refused" || bad "wrote through .sdlc/generator link"
newtarget t24d https://github.com/acme/app.git; mkdir -p .claude/skills "$tmp/elsewhere2"; ln -s "$tmp/elsewhere2" .claude/skills/sdlc-tailor
o=$(out init --owners @a/b --agent claude 2>&1); [ $? -ne 0 ] && [ -z "$(ls "$tmp/elsewhere2")" ] && ok "symlinked tailor skill dir refused" || bad "wrote through skill link"
# CODEOWNERS coverage matches what GitHub enforces
newtarget t24e https://github.com/acme/app.git; out init --owners @a/b >/dev/null; git add -A
cov() { printf '%b' "$1" > CODEOWNERS; o=$(out check); if has "$o" "CODEOWNERS covers .sdlc/"; then r=yes; else r=no; fi; [ $r = "$2" ] || bad "CODEOWNERS $1: expected $2"; }
f0=$fail; fail=0
cov '/.sdlc/ dev@example.com\n' no
cov '**/.sdlc/ @a/b\n' yes
cov '/.sdlc/ @a/b\r\n' yes
cov '/.sdlc/ @a/b\r\n/.sdlc/\r\n' no
cov '/.sdlc/ @a/b\n/.sdlc/config\n' no
cov '/.sdlc/ @a/b\n.sdlc/policy/\n' no
cov '/.sdlc/config\n/.sdlc/ @a/b\n' yes
cov '/.sdlc/ @a/b\n/docs/\n' yes
[ $fail -eq 0 ] && { ok "CODEOWNERS coverage: emails refused, **/, CRLF, ownerless narrower rules"; fail=$f0; }
sed -i 's/^  agent_accounts:.*/  agent_accounts: [bot]/' .sdlc/policy/profiles.yml
printf '/.sdlc/ @bot\r\n' > CODEOWNERS; o=$(out check); has "$o" "agent account bot is a code owner" && ok "CRLF does not hide an agent owner" || bad "CRLF hid an agent owner"
echo '* @a/b' > CODEOWNERS; mkdir -p .github; echo '/src/ @a/b' > .github/CODEOWNERS; o=$(out check)
has "$o" "does not give .sdlc/ an owner" && ok "check reads .github/CODEOWNERS first, as GitHub does" || bad "root CODEOWNERS masked .github/"
# the symlink preflight names every entry separately (a missing space once merged two)
grep -q '^  for g in .* \.claude/agents \.claude/agents/gate-reviewer\.md ' "$I" && ok "preflight list intact" || bad "preflight list corrupted"

# 20 wiring check cannot be fooled by a string, a comment, a single matcher, or onFailure override
newtarget t25 https://github.com/acme/app.git; out init --owners @a/b --agent claude --team none >/dev/null; git add -A
cp .claude/settings.json "$tmp/settings.good"
printf '{"_comment":"agents/claude-code/guard.sh Edit|Write onFailure block","hooks":{}}\n' > .claude/settings.json; o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire" && ok "guard path only in a comment fails" || bad "guard path only in a comment fails"
sed 's/"onFailure": "block"/"onFailure": "continue"/' "$tmp/settings.good" > .claude/settings.json; o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire" && ok "onFailure=continue fails" || bad "onFailure=continue fails"
python3 -c '
import json,sys
d=json.load(open(sys.argv[1])); d["hooks"]["PreToolUse"]=[d["hooks"]["PreToolUse"][0]]
print(json.dumps(d,indent=2))' "$tmp/settings.good" > .claude/settings.json
[ "$(grep -c 'agents/claude-code/guard\.sh' .claude/settings.json)" -eq 1 ] && grep -q '"matcher": "Bash"' .claude/settings.json && ok "single-matcher fixture has only the Bash guard entry" || bad "single-matcher fixture invalid (python3 missing?)"
o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire" && ok "single matcher (no Edit|Write) fails" || bad "single matcher fails"
cp "$tmp/settings.good" .claude/settings.json; o=$(out check); [ $? -eq 0 ] && ok "template wiring passes" || bad "template wiring passes"
# 20b team spawn hook: installed with the guard; check requires its wiring once an agent team is installed (docs/13)
[ -x .sdlc/agents/claude-code/spawn.sh ] && grep -q '"Agent|Task"' .claude/settings.json && ok "spawn hook installed and wired by the template" || bad "spawn hook installed and wired"
o=$(out check); has "$o" "team spawn hook" && bad "spawn check must stay silent without a team" || ok "no team installed: spawn wiring not required"
mkdir -p .sdlc/team && printf 'roles:\n  - id: developer\n    consults: []\n' > .sdlc/team/roles.yml
o=$(out check); has "$o" "claude: team spawn hook wired" && ok "team installed: check verifies the spawn hook" || bad "spawn hook check ($o)"
python3 -c '
import json,sys
d=json.load(open(sys.argv[1])); d["hooks"]["PreToolUse"]=[e for e in d["hooks"]["PreToolUse"] if e.get("matcher")!="Agent|Task"]
print(json.dumps(d,indent=2))' "$tmp/settings.good" > .claude/settings.json
o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire .sdlc/agents/claude-code/spawn.sh" && ok "team installed without the spawn hook fails check" || bad "missing spawn hook must fail ($o)"
rm -r .sdlc/team; cp "$tmp/settings.good" .claude/settings.json
printf '{"disableAllHooks": "true"}\n' > .claude/settings.local.json; o=$(out check); [ $? -ne 0 ] && has "$o" "hooks disabled" && ok "disableAllHooks string form detected" || bad "disableAllHooks string form"
rm .claude/settings.local.json
# changing agent= in config must not switch the claude check off
sed -i 's/^agent=.*/agent=none/' .sdlc/config
printf '{}\n' > .claude/settings.json; o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire" && has "$o" "although .sdlc/config agent= omits it" && ok "agent=none in config does not skip the claude check" || bad "agent=none must not skip claude check"

# 21 release tooling and audit hook are installed, tracked and reported
newtarget t26 https://github.com/acme/app.git; out init --owners @a/b --agent claude >/dev/null; git add -A
for f in .sdlc/release/release.sh .sdlc/release/verify.sh .sdlc/release/audit-report.sh .sdlc/agents/claude-code/audit.sh; do [ -x "$f" ] && grep -q "  $f\$" .sdlc/MANIFEST || bad "not installed+tracked: $f"; done; ok "release scripts and audit hook installed, executable, hash-tracked"
[ -f .sdlc/release/allowed_signers ] && ! grep -q "allowed_signers" .sdlc/MANIFEST && ok "allowed_signers is user config (copied once, not hash-tracked)" || bad "allowed_signers is config"
grep -q 'agents/claude-code/audit.sh' .claude/settings.json && ok "settings template wires the audit hook" || bad "audit hook wired in settings"
o=$(out check); [ $? -eq 0 ] && has "$o" "info release signers: 0 configured" && has "$o" "info agent audit hook: wired" && ok "check reports signers and audit hook wiring (info)" || bad "check info lines ($o)"
printf 'alice@example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIexample\n' >> .sdlc/release/allowed_signers
o=$(out init --owners @a/b --agent claude); has "$o" "KEEP   .sdlc/release/allowed_signers (your config)" && grep -q alice .sdlc/release/allowed_signers && ok "re-init keeps edited allowed_signers" || bad "re-init keeps allowed_signers"
git add -A; o=$(out check); [ $? -eq 0 ] && has "$o" "info release signers: 1 configured" && ok "editing the trust anchor is surfaced, not a drift failure (code owners review it)" || bad "signers surfaced ($o)"
echo '# x' >> .sdlc/release/release.sh; o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/release/release.sh" && ok "tampered release script detected" || bad "tampered release script"
sh "$I" init --force --owners @a/b --agent claude >/dev/null 2>&1; git add -A
printf '{"tool_name":"Bash","tool_input":{"command":"git status"}}' | sh .sdlc/agents/claude-code/audit.sh; [ $? -eq 0 ] && [ -f .sdlc/out/agent-audit.jsonl ] && ok "installed audit hook writes to .sdlc/out (git-ignored)" || bad "installed audit hook"
git check-ignore -q .sdlc/out/agent-audit.jsonl && ! git status --short --untracked-files=all | grep -q 'agent-audit' && ok "audit log is git-ignored" || bad "audit log must be git-ignored"
python3 -c '
import json,sys
d=json.load(open(".claude/settings.json")); d["hooks"]["PreToolUse"]=[x for x in d["hooks"]["PreToolUse"] if x.get("matcher")]
json.dump(d,open(".claude/settings.json","w"),indent=2)'
o=$(out check); [ $? -eq 0 ] && has "$o" "info agent audit hook: not wired" && ok "audit hook is optional: unwired is reported but does not fail check" || bad "audit optional ($o)"
# 22 agent team: --team core|full|none (ADR 0011)
tm_yml() { for f in roles lanes specialists; do [ -f ".sdlc/team/$f.yml" ] && grep -q "  \.sdlc/team/$f\.yml\$" .sdlc/MANIFEST || return 1; done; }
newtarget t27 https://github.com/acme/app.git; o=$(out init --owners @a/b --agent claude); git add -A
n=$(ls .claude/agents/*.md | wc -l)
tm_yml && [ "$n" -eq 10 ] && [ -f .claude/agents/developer.md ] && [ -f .claude/agents/gate-reviewer.md ] && [ ! -e .claude/agents/ux.md ] && [ ! -e .claude/agents/perf.md ] && ok "default team core: 3 yml tracked, 10 agents (9 + gate-reviewer), no specialists" || bad "default team core ($n agents)"
has "$o" "agent=claude team=core" && grep -q '^team=core' .sdlc/config && ok "header and config record team=core" || bad "team=core recorded"
o=$(out check); [ $? -eq 0 ] && has "$o" "ok   team: .sdlc/team files tracked (core)" && has "$o" "info team: core" && ok "check reports the tracked team" || bad "check team ($o)"
# 22b tampered team file
echo '# tampered' >> .sdlc/team/roles.yml; o=$(out check); [ $? -ne 0 ] && has "$o" "modified .sdlc/team/roles.yml" && ok "tampered .sdlc/team/roles.yml detected" || bad "tampered roles.yml"
out init --owners @a/b --agent claude --force >/dev/null; git add -A
# 22c installed spawn hook, run in the installed target, uses the installed team
printf '{"tool_name":"Agent","agent_id":"a1","agent_type":"developer","tool_input":{"description":"x","prompt":"p","subagent_type":"tester"}}' | sh .sdlc/agents/claude-code/spawn.sh >/dev/null 2>&1; [ $? -eq 2 ] && ok "installed spawn.sh blocks developer -> tester using .sdlc/team" || bad "installed spawn.sh block"
# 22d team installed, spawn hook unwired fails check
cp .claude/settings.json "$tmp/t27.good"
python3 -c '
import json,sys
d=json.load(open(sys.argv[1])); d["hooks"]["PreToolUse"]=[e for e in d["hooks"]["PreToolUse"] if e.get("matcher")!="Agent|Task"]
print(json.dumps(d,indent=2))' "$tmp/t27.good" > .claude/settings.json
o=$(out check); [ $? -ne 0 ] && has "$o" "does not wire .sdlc/agents/claude-code/spawn.sh" && ok "team installed, spawn hook unwired: check fails" || bad "unwired spawn hook ($o)"
cp "$tmp/t27.good" .claude/settings.json
# 22e .agent-work TODO
o=$(out init --owners @a/b --agent claude); has "$o" "add '.agent-work/' to .gitignore" && ok ".agent-work TODO shown without an ignore line" || bad ".agent-work TODO shown"
echo '.agent-work/' > .gitignore; o=$(out init --owners @a/b --agent claude); has "$o" "agent-work" && bad ".agent-work TODO must disappear once ignored" || ok ".agent-work TODO gone once .gitignore ignores it"
# 22f full adds the 6 specialists; re-init without --team keeps full
newtarget t28 https://github.com/acme/app.git; o=$(out init --owners @a/b --agent claude --team full); git add -A
n=$(ls .claude/agents/*.md | wc -l)
specs() { for s in writer compliance data devops perf ux; do [ -f ".claude/agents/$s.md" ] || return 1; done; }
{ tm_yml && [ "$n" -eq 16 ] && specs && has "$o" "team=full"; } && grep -q '^team=full' .sdlc/config && ok "--team full: 16 agents (6 specialists flat), team=full recorded" || bad "team full ($n agents)"
o=$(out init --owners @a/b --agent claude); grep -q '^team=full' .sdlc/config && has "$o" "team=full" && ok "re-init without --team keeps team=full" || bad "re-init keeps team=full"
# 22g none installs nothing team-related; existing developer.md kept
newtarget t29 https://github.com/acme/app.git; o=$(out init --owners @a/b --agent claude --team none); n=$(ls .claude/agents/*.md | wc -l)
[ ! -e .sdlc/team ] && [ "$n" -eq 1 ] && [ -f .claude/agents/gate-reviewer.md ] && has "$o" "team=none" && grep -q '^team=none' .sdlc/config && ! has "$o" "agent-work" && ok "--team none: no .sdlc/team, only gate-reviewer, team=none recorded" || bad "team none ($n agents)"
newtarget t30 https://github.com/acme/app.git; mkdir -p .claude/agents; echo mine > .claude/agents/developer.md
o=$(out init --owners @a/b --agent claude); [ "$(cat .claude/agents/developer.md)" = mine ] && has "$o" "SKIP.*developer.md" && ok "existing .claude/agents/developer.md kept and reported SKIP" || bad "developer.md kept ($o)"
# 23 team edge cases
newtarget t31 https://github.com/acme/app.git; out init --owners @a/b --agent claude >/dev/null; git add -A
sed -i 's/^team=.*/team=none/' .sdlc/config; o=$(out check)
[ $? -eq 0 ] && has "$o" "info agent team is installed; checking it although .sdlc/config team= omits it" && has "$o" "ok   team: .sdlc/team files tracked (core)" && has "$o" "info team: core" && ok "config team=none while MANIFEST lists the team: info line, team checked as core" || bad "team=none config with tracked team ($o)"
sed -i 's/^team=.*/team=core/' .sdlc/config; sed -i '/  \.sdlc\/team\/lanes\.yml$/d' .sdlc/MANIFEST; o=$(out check)
[ $? -ne 0 ] && has "$o" "team: MANIFEST lacks .sdlc/team/lanes.yml" && ok "MANIFEST missing a team file fails check" || bad "MANIFEST lacks lanes.yml ($o)"
sed -i '/  \.sdlc\/team\/roles\.yml$/d' .sdlc/MANIFEST; o=$(out check)
[ $? -ne 0 ] && has "$o" "team: MANIFEST lacks .sdlc/team/roles.yml" && ok "config team=core but MANIFEST lacks roles.yml: team check still runs" || bad "team check without roles.yml in MANIFEST ($o)"
cd "$tmp/t1"
o=$(out init --team foo 2>&1); [ $? -ne 0 ] && has "$o" "--team must be core, full or none" && ok "invalid --team rejected" || bad "invalid --team rejected ($o)"
o=$(out init --team 2>&1); [ $? -ne 0 ] && has "$o" "missing value for --team" && ok "--team without a value rejected" || bad "--team without a value rejected ($o)"
newtarget t32 https://github.com/acme/app.git; o=$(out init --owners @a/b --team core)
tm_yml && [ ! -e .claude ] && has "$o" "add '.agent-work/' to .gitignore" && ok "--team core without --agent claude: 3 yml, .agent-work TODO, no .claude/agents" || bad "team core without claude ($o)"
ao=$(echo "$o" | grep -n 'agent controls here' | head -1 | cut -d: -f1); [ -z "$ao" ] && ok "no agent: no 'agent controls' TODO" || bad "unexpected agent TODO"
for sp in .agent-work /.agent-work/ /.agent-work; do printf '%s\n' "$sp" > .gitignore; o=$(out init --owners @a/b --team core); has "$o" "agent-work" && bad ".agent-work TODO must disappear for ignore spelling $sp" || ok ".agent-work TODO suppressed by '$sp'"; done
newtarget t33 https://github.com/acme/app.git; o=$(out init --owners @a/b --agent claude)
a1=$(echo "$o" | grep -n 'agent controls here' | head -1 | cut -d: -f1); a2=$(echo "$o" | grep -n "add '.agent-work/'" | head -1 | cut -d: -f1)
[ -n "$a1" ] && [ -n "$a2" ] && [ "$a2" -gt "$a1" ] && ok ".agent-work TODO comes after the agent-controls TODO" || bad "TODO order ($a1 $a2)"
# downgrade: --team none after core leaves .sdlc/team/ on disk (never deleted), check must flag it
newtarget t34 https://github.com/acme/app.git; out init --owners @a/b --agent claude >/dev/null; o=$(out init --owners @a/b --agent claude --team none); git add -A
o=$(out check); [ $? -ne 0 ] && [ -f .sdlc/team/roles.yml ] && has "$o" "team: .sdlc/team/ exists but is not tracked (left over after --team none?); remove .sdlc/team/ or re-run init --team core" && ok "downgrade to --team none leaves .sdlc/team/, check fails with guidance" || bad "downgrade check ($o)"
exit $fail

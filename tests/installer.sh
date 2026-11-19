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

# 12 kit update flow with a copied kit
k="$tmp/kit"; mkdir "$k"; cp -R "$root/core" "$root/adapters" "$root/installer" "$root/VERSION" "$k/"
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
o=$(out init --agent cursor 2>&1); [ $? -ne 0 ] && ok "unsupported agent rejected" || bad "unsupported agent rejected"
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
exit $fail

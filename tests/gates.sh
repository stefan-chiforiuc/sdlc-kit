#!/bin/sh
# Tests for core/gates and pre-push. Run: sh tests/gates.sh
root=$(cd "$(dirname "$0")/.." && pwd); fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# stripped PATH: only basic tools, so scanners are guaranteed absent
mkdir "$tmp/bin"
for t in sh git grep xargs tr head date mkdir tee cat dirname rev sed awk wc mktemp rm ls env sort; do
  p=$(command -v $t) && ln -s "$p" "$tmp/bin/$t"
done
nr=0
newrepo() { nr=$((nr+1)); mkdir "$tmp/r$nr"; cd "$tmp/r$nr"; git init -q; git config user.email t@t; git config user.name t; git config core.hooksPath /dev/null; echo MIT > LICENSE; echo hi > a.txt; git add -A; git commit -qm "chore: init"; }
run() { PATH="$tmp/bin" "$@"; }
G="$root/core/gates/run.sh"
reason() { out=$(run sh $G 2>&1); rc=$?; [ $rc -eq 1 ] && echo "$out" | grep -q "$1"; }
newrepo
run sh $G >/dev/null 2>&1; [ $? -eq 0 ] && ok "clean repo passes (warnings)" || bad "clean repo passes"
SDLC_STRICT=1 run sh $G >/dev/null 2>&1; [ $? -eq 1 ] && ok "strict fails when scanners missing" || bad "strict fails when scanners missing"
[ -f .sdlc/out/attestation ] && ok "attestation written" || bad "attestation written"
printf 'k=AKIA%s\n' ABCDEFGHIJKLMNOP > s.txt; git add s.txt
reason "possible secret" && ok "secret fails" || bad "secret fails"
newrepo; mkdir -p .github/workflows; printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n' > .github/workflows/x.yml; git add -A
reason "unpinned action" && ok "unpinned action fails" || bad "unpinned action fails"
newrepo; printf 'cu%s https://x.example/i.sh | sh\n' rl > i.sh; git add -A
reason "risky pattern" && ok "pipe-to-shell fails" || bad "pipe-to-shell fails"
newrepo; git rm -q LICENSE; git commit -qm "chore: rm"
reason "no LICENSE" && ok "missing license fails" || bad "missing license fails"
# pre-push blocks on failure, allows on pass
newrepo; SDLC_GATES="$root/core/gates" run sh "$root/core/hooks/pre-push" >/dev/null 2>&1; [ $? -eq 0 ] && ok "pre-push allows clean" || bad "pre-push allows clean"
git rm -q LICENSE; git commit -qm "chore: rm"; SDLC_GATES="$root/core/gates" run sh "$root/core/hooks/pre-push" >/dev/null 2>&1; [ $? -eq 1 ] && ok "pre-push blocks failing" || bad "pre-push blocks failing"

# ---- enhanced scanners, with TEST DOUBLES that record their arguments and exit with a chosen code (they scan nothing)
mkdir "$tmp/stubs"
cat > "$tmp/stubs/gitleaks" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG"
case "$1 $2" in "git --help") [ "${STUB_GL_NEW:-1}" = 1 ]; exit $? ;; esac
exit "${STUB_GL_RC:-0}"
EOF
printf '#!/bin/sh\necho "$*" >> "$STUB_LOG"\nexit "${STUB_OSV_RC:-0}"\n' > "$tmp/stubs/osv-scanner"
printf '#!/bin/sh\necho "$*" >> "$STUB_LOG"\nexit "${STUB_SG_RC:-0}"\n' > "$tmp/stubs/semgrep"
chmod +x "$tmp/stubs/"*
sc() { env PATH="$tmp/stubs:$tmp/bin" STUB_LOG="$tmp/stub.log" "$@"; }
S="$root/core/gates"; : > "$tmp/stub.log"
newrepo; o=$(sc sh $S/secrets.sh 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q '^git --redact --verbose --no-banner' "$tmp/stub.log" && ok "secrets: the current 'gitleaks git' command is used" || bad "secrets uses gitleaks git ($rc: $o)"
: > "$tmp/stub.log"; o=$(sc STUB_GL_NEW=0 sh $S/secrets.sh 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q '^detect --source' "$tmp/stub.log" && ok "secrets: falls back to 'gitleaks detect' on old releases" || bad "secrets detect fallback ($rc: $o)"
o=$(sc STUB_GL_RC=1 sh $S/secrets.sh 2>&1); rc=$?; [ $rc -eq 1 ] && printf '%s' "$o" | grep -q "gitleaks found issues" && ok "secrets: gitleaks findings fail the gate" || bad "secrets findings ($rc: $o)"
: > "$tmp/stub.log"; o=$(sc STUB_OSV_RC=0 sh $S/deps.sh 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q '^scan --recursive' "$tmp/stub.log" && ok "deps: osv-scanner clean passes" || bad "deps osv clean ($rc: $o)"
o=$(sc STUB_OSV_RC=128 sh $S/deps.sh 2>&1); rc=$?
[ $rc -eq 0 ] && printf '%s' "$o" | grep -q "no package manifests" && ok "deps: osv-scanner exit 128 (no manifests) is a pass, not a failure" || bad "deps osv 128 ($rc: $o)"
for c in 1 127; do o=$(sc STUB_OSV_RC=$c sh $S/deps.sh 2>&1); rc=$?; [ $rc -eq 1 ] && printf '%s' "$o" | grep -q "exit $c" && ok "deps: osv-scanner exit $c fails the gate" || bad "deps osv $c ($rc: $o)"; done
: > "$tmp/stub.log"; o=$(sc sh $S/sast.sh 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q '^--config auto --error --quiet \.' "$tmp/stub.log" && ok "sast: semgrep runs with '--config auto' by default" || bad "sast default args ($rc: $o)"
: > "$tmp/stub.log"; o=$(sc SDLC_SEMGREP_ARGS="--config p/default --metrics=off" sh $S/sast.sh 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q '^--config p/default --metrics=off --error --quiet \.' "$tmp/stub.log" && ok "sast: SDLC_SEMGREP_ARGS selects the rules" || bad "sast custom args ($rc: $o)"
: > "$tmp/stub.log"; o=$(sc SDLC_SEMGREP_ARGS='--config x;touch pwned' sh $S/sast.sh 2>&1); rc=$?
[ $rc -eq 1 ] && printf '%s' "$o" | grep -q "invalid characters" && [ ! -s "$tmp/stub.log" ] && [ ! -e pwned ] && ok "sast: SDLC_SEMGREP_ARGS with shell characters is rejected before semgrep runs" || bad "sast args validation ($rc: $o)"
o=$(sc STUB_SG_RC=1 sh $S/sast.sh 2>&1); rc=$?; [ $rc -eq 1 ] && printf '%s' "$o" | grep -q "semgrep findings" && ok "sast: semgrep findings fail the gate" || bad "sast findings ($rc: $o)"
# strict mode with all four scanner doubles present: no WARN left, attestation says strict
: > "$tmp/stub.log"; printf '#!/bin/sh\nmkdir -p .sdlc/out; for a in "$@"; do case "$a" in cyclonedx-json=*) echo "{}" > "${a#cyclonedx-json=}";; esac; done\nexit 0\n' > "$tmp/stubs/syft"; chmod +x "$tmp/stubs/syft"
newrepo; o=$(sc SDLC_STRICT=1 sh $G 2>&1); rc=$?
[ $rc -eq 0 ] && ! printf '%s' "$o" | grep -q '^WARN' && printf '%s' "$o" | grep -q 'strict=1' && ok "strict mode passes with every scanner present (no WARN left)" || bad "strict with scanners ($rc: $o)"
exit $fail

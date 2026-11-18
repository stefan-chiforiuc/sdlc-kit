#!/bin/sh
# Tests for core/hooks. Run: sh tests/hooks.sh
root=$(cd "$(dirname "$0")/.." && pwd); fail=0
t() { # name expected_exit cmd...
  name=$1; want=$2; shift 2
  "$@" >/dev/null 2>&1; got=$?
  if [ "$got" -eq "$want" ]; then echo "ok   $name"; else echo "FAIL $name (got $got want $want)"; fail=1; fi
}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
msg() { printf '%s\n' "$1" > "$tmp/m"; echo "$tmp/m"; }
t "valid commit"        0 "$root/core/hooks/commit-msg" "$(msg 'feat(core): add hooks')"
t "valid no scope"      0 "$root/core/hooks/commit-msg" "$(msg 'docs: update plan')"
t "merge allowed"       0 "$root/core/hooks/commit-msg" "$(msg 'Merge branch x')"
t "bad commit"          1 "$root/core/hooks/commit-msg" "$(msg 'added stuff')"
t "uppercase type"      1 "$root/core/hooks/commit-msg" "$(msg 'Feat: x')"
# pre-commit in a scratch repo
cd "$tmp" && git init -q r && cd r && git config user.email t@t && git config user.name t
echo hello > a.txt && git add a.txt
t "clean staged"        0 "$root/core/hooks/pre-commit"
printf 'key=AKIA%s\n' ABCDEFGHIJKLMNOP > b.txt && git add b.txt
t "secret staged"       1 "$root/core/hooks/pre-commit"
exit $fail

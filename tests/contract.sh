#!/bin/sh
# Platform adapter contract (ADR 0016). Run: sh tests/contract.sh
# Every gate in gates.yml is listed exactly once in a manifest: under `satisfies`, or under `unsupported` as `- <gate>: <reason>`.
root=$(cd "$(dirname "$0")/.." && pwd); fail=0
ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# contract GATES_FILE MANIFEST: one line per violation, exit 1 if any. An adapter with unsupported gates must also implement the acknowledgement.
contract() {
  awk '
    function err(m) { print m; e = 1 }
    FNR == 1 { file++ }
    { sub(/\r$/, "") }
    file == 1 { if ($1 == "-") { if ($2 == "id:" && $3 ~ /^[a-z][a-z0-9-]*$/) { gate[$3] = 1; n++ } else err("unreadable gate: " $0) } next }
    /^[^ #]/ { sec = ($0 ~ /^satisfies:/) ? "satisfies" : ($0 ~ /^unsupported:/) ? "unsupported" : ""
               if (sec != "" && $0 !~ /^[a-z]+:[ \t]*(#.*)?$/) err(sec " must be a block list"); if (sec != "" && had[sec]++) err(sec " appears twice"); next }
    sec == "" || /^[ \t]*(#.*)?$/ { next }
    !/^  - [a-z]/ { err("unreadable line under " sec ": " $0); next }
    { l = substr($0, 5); id = l; sub(/[^a-z0-9-].*/, "", id); rest = substr(l, length(id) + 1)
      if (!(id in gate)) err("unknown gate " id)
      if (id in seen) err("gate " id " listed more than once"); seen[id] = 1
      if (sec == "satisfies" && rest !~ /^[ \t]*(#.*)?$/) err("gate " id ": unexpected text under satisfies")
      if (sec == "unsupported") { if (rest !~ /^:[ \t]+[A-Za-z][^ \t]*[ \t]+[^ \t#]+[ \t]+[^ \t#]/) err("gate " id " unsupported without a reason (plain text, three words or more)"); uns = 1 } }
    END { if (!n) err("no gates found"); for (g in gate) if (!(g in seen)) err("missing gate " g); exit e ? 1 : (uns ? 10 : 0) }
  ' "$1" "$2"; c=$?   # 10 = fine so far, but a gate is unsupported; awk itself exits 1 or 2 when it cannot read a file
  [ $c -eq 10 ] || return $c
  grep -qs 'SDLC_ACK_UNSUPPORTED' "$(dirname "$2")/apply.sh" && return 0
  echo "unsupported gates but apply.sh does not implement SDLC_ACK_UNSUPPORTED"; return 1
}

# --- fixtures: the check must be able to fail
printf 'gates:\n  - id: g-one   # x\n  - id: g-two\n' > "$tmp/gates.yml"
fx() { mkdir -p "$tmp/$1"; printf '%b' "$2" > "$tmp/$1/manifest.yml"; out=$(contract "$tmp/gates.yml" "$tmp/$1/manifest.yml"); rc=$?; }
yes() { fx "$1" "$2"; [ $rc -eq 0 ] && ok "accepts $1" || bad "accepts $1: $out"; }
no() { fx "$1" "$2"; [ $rc -ne 0 ] && printf '%s\n' "$out" | grep -qF -- "$3" && ok "rejects $1" || bad "rejects $1 (got: $out)"; }
yes all-satisfied 'kind: platform\nsatisfies:\n  - g-one  # how\n  - g-two\nlimits:\n  - g-one: a note is not a listing\n'
yes crlf 'satisfies:\r\n  - g-one\r\n  - g-two\r\n'
mkdir -p "$tmp/acked" "$tmp/only-unsupported"; echo ': "${SDLC_ACK_UNSUPPORTED:-}"' | tee "$tmp/acked/apply.sh" > "$tmp/only-unsupported/apply.sh"
yes acked 'satisfies:\n  - g-one\nunsupported:\n  - g-two: the platform has no such rule\n'
yes only-unsupported 'unsupported:\n  - g-one: has no such rule\n  - g-two: has no such rule\n'
no missing 'satisfies:\n  - g-one\n' 'missing gate g-two'
no missing-in-limits 'satisfies:\n  - g-one\nlimits:\n  - g-two: only a note\n' 'missing gate g-two'
no commented 'satisfies:\n  - g-one\n  # - g-two\n' 'missing gate g-two'
no duplicate 'satisfies:\n  - g-one\n  - g-two\n  - g-one\n' 'gate g-one listed more than once'
no in-both 'satisfies:\n  - g-one\n  - g-two\nunsupported:\n  - g-two: has no such rule\n' 'gate g-two listed more than once'
no unknown 'satisfies:\n  - g-one\n  - g-two\n  - g-three\n' 'unknown gate g-three'
no prefix-name 'satisfies:\n  - g-one\n  - g-two-x\n' 'missing gate g-two'
no reasonless 'satisfies:\n  - g-one\nunsupported:\n  - g-two\n' 'g-two unsupported without a reason'
no reason-is-a-comment 'satisfies:\n  - g-one\nunsupported:\n  - g-two: # todo\n' 'g-two unsupported without a reason'
no empty-quotes 'satisfies:\n  - g-one\nunsupported:\n  - g-two: ""\n' 'g-two unsupported without a reason'
no no-acknowledgement 'satisfies:\n  - g-one\nunsupported:\n  - g-two: has no such rule\n' 'does not implement SDLC_ACK_UNSUPPORTED'
no flow-list 'satisfies: [g-one, g-two]\n' 'must be a block list'
no other-indent 'satisfies:\n  - g-one\n    - g-two\n' 'unreadable line'
no repeated-section 'satisfies:\n  - g-one\nsatisfies:\n  - g-two\n' 'satisfies appears twice'
for x in '~' '|' '{}' TODO n/a 'not possible' '- - -'; do no "placeholder" "satisfies:\n  - g-one\nunsupported:\n  - g-two: $x\n" 'g-two unsupported without a reason'; done
mkdir -p "$tmp/unreadable"; cp "$tmp/acked/apply.sh" "$tmp/unreadable/"
contract "$tmp/nope.yml" "$tmp/acked/manifest.yml" >/dev/null 2>&1 && bad "accepts a missing gates file" || ok "rejects a missing gates file"
contract "$tmp/gates.yml" "$tmp/unreadable/manifest.yml" >/dev/null 2>&1 && bad "accepts a missing manifest" || ok "rejects a missing manifest"
printf 'gates:\n  - id: g-one\n  - name: x\n    id: g-two\n' > "$tmp/gates.yml"; no odd-gate-shape 'satisfies:\n  - g-one\n' 'unreadable gate'
: > "$tmp/gates.yml"; no empty-gates 'satisfies:\n' 'no gates found'

# --- the real manifests
seen=0
for m in "$root"/adapters/platform/*/manifest.yml; do
  [ -f "$m" ] || continue; seen=1; n=$(basename "$(dirname "$m")")
  out=$(contract "$root/core/policy/gates.yml" "$m") && ok "$n manifest" || bad "$n manifest: $out"
done
for d in "$root"/adapters/platform/*/; do [ -f "$d/manifest.yml" ] || bad "$d has no manifest.yml"; done
grep -q '^unsupported:' "$root/adapters/platform/github/manifest.yml" && bad "github must satisfy every gate" || ok "github satisfies every gate"
[ $seen -eq 1 ] || bad "no platform manifests found"
exit $fail

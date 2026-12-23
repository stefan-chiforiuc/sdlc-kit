# Shared helpers (sourced). Validation, authenticated API calls, JSON reading. POSIX sh + awk.
LC_ALL=C; export LC_ALL
set -f   # no file name expansion anywhere: list prefixes such as [1-3] would otherwise match files called 1, 2 or 3 and entries would vanish
die() { echo "${0##*/}: $*" >&2; exit 1; }
nl='
'
# valid VALUE REGEX: whole value must match; embedded newlines are rejected (grep alone checks per line)
valid() { case "$1" in *"$nl"*) return 1 ;; esac; printf '%s' "$1" | grep -Eq "$2"; }
lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

api=${SDLC_API:-https://gitlab.com/api/v4}
valid "$api" '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._/-]*)?$' || die "SDLC_API must be an https URL without credentials, e.g. https://gitlab.com/api/v4"
api=${api%/}

# project path with any number of subgroups, read from origin only when origin's HOST is gitlab.com
origin_path() {
  _u=$(git remote get-url origin 2>/dev/null)
  case "$_u" in
    *://*) _r=${_u#*://}; _h=${_r%%/*}; _p=${_r#*/}; _h=${_h##*@}; _h=${_h%%:*} ;;
    *:*) _h=${_u%%:*}; _p=${_u#*:}; _h=${_h##*@} ;;
    *) return 0 ;;
  esac
  case "$(lower "$_h")" in gitlab.com|altssh.gitlab.com) printf '%s' "${_p%.git}" ;; esac
}
repo=${SDLC_REPO:-$(origin_path)}
valid "$repo" '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)+$' || die "set SDLC_REPO=group/project or group/subgroup/project (letters, digits, . _ -)"
case "/$repo/" in */./*|*/../*) die "invalid SDLC_REPO" ;; esac
urlenc() { printf '%s' "$1" | sed 's#/#%2F#g'; }   # inputs are validated: only '/' needs encoding
proj="/projects/$(urlenc "$repo")"

# Token goes to curl via a private header file, never argv (not visible in ps). need_token must run in the MAIN shell
# before any $(call ...): the temp dir is created once and removed by the EXIT trap.
_dir=""
cleanup() { [ -z "$_dir" ] || rm -rf "$_dir"; }
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM HUP
need_token() {
  [ -z "$_dir" ] || return 0
  valid "$GITLAB_TOKEN" '^[A-Za-z0-9._=-]+$' || die "GITLAB_TOKEN required (one line, token characters only)"
  _dir=$(mktemp -d) || die "mktemp failed"; chmod 700 "$_dir"
  printf 'PRIVATE-TOKEN: %s\nContent-Type: application/json\n' "$GITLAB_TOKEN" > "$_dir/hdr"; chmod 600 "$_dir/hdr"
}
# call METHOD PATH [DATA]: response body on stdout, return 0 only on HTTP 2xx; otherwise one line on stderr (status + the API's own
# message, never the token) and return 22. Redirects fail (moved project). No status is read as a plan limit: GitLab answers 403 for
# other reasons too, e.g. when CI/CD is turned off.
call() {
  need_token; : > "$_dir/body"
  if [ -n "$3" ]; then _c=$(curl -sS -X "$1" -H "@$_dir/hdr" -d "$3" -o "$_dir/body" -w '%{http_code}' "$api$2" 2>/dev/null)
  else _c=$(curl -sS -X "$1" -H "@$_dir/hdr" -o "$_dir/body" -w '%{http_code}' "$api$2" 2>/dev/null); fi
  _rc=$?
  [ $_rc -eq 0 ] || { echo "gitlab: $1 $2: network error (curl exit $_rc)" >&2; return 22; }
  case "$_c" in
    2??) cat "$_dir/body"; return 0 ;;
    3??) echo "gitlab: HTTP $_c on $1 $2: redirect (renamed or moved project? check SDLC_REPO)" >&2; return 22 ;;
    "") echo "gitlab: $1 $2: no HTTP status returned (proxy or curl problem)" >&2; return 22 ;;
  esac
  _m=$(tr -d '\n\r' < "$_dir/body" | grep -oE '"(message|error)" *: *"[^"]*"' | head -1 | sed 's/^"[a-z]*" *: *"//; s/"$//' | tr -c '[:print:]' '?' | cut -c1-200)
  echo "gitlab: HTTP $_c on $1 $2: ${_m:-no message}" >&2; return 22
}
# flat: JSON on stdin -> one "path<TAB>value" line per scalar, e.g. [0].push_access_levels[1].access_level<TAB>40. Empty containers print [] or {}.
# Anything but one complete JSON value fails with no output, so a cut-off or HTML answer never looks like "nothing found".
flat() { awk '
  function ch() { return substr(s, i, 1) }
  function ws() { while (i <= n && ch() ~ /[ \t\r\n]/) i++ }
  function put(p, x) { o[++m] = p "\t" x }
  function str(  c, d, r) {
    r = ""
    for (i++; i <= n; ) {
      c = ch()
      if (c == "\"") { i++; return r }
      if (c ~ /[\001-\037]/) break
      if (c == "\\") { d = substr(s, i + 1, 1); r = r ((d == "\"" || d == "/" || d == "\\") ? d : c d); i += 2 }
      else { r = r c; i++ }
    }
    bad = 1; return ""
  }
  function val(p,  c, k, t) {
    ws(); c = ch()
    if (c == "{") {
      i++; ws(); if (ch() == "}") { i++; put(p, "{}"); return }
      while (!bad) {
        ws(); if (ch() != "\"") { bad = 1; return }
        k = str(); gsub(/[^A-Za-z0-9_-]/, "?", k)
        ws(); if (ch() != ":") { bad = 1; return }
        i++; val(p == "" ? k : p "." k); if (bad) return
        ws(); c = ch(); i++
        if (c == "}") return
        if (c != ",") bad = 1
      }
      return
    }
    if (c == "[") {
      i++; ws(); if (ch() == "]") { i++; put(p, "[]"); return }
      for (k = 0; !bad; k++) {
        val(p "[" k "]"); if (bad) return
        ws(); c = ch(); i++
        if (c == "]") return
        if (c != ",") bad = 1
      }
      return
    }
    if (c == "\"") { t = str(); if (!bad) put(p, t); return }
    if (match(substr(s, i, 40), /^(true|false|null|-?[0-9][0-9.eE+-]*)/)) { put(p, substr(s, i, RLENGTH)); i += RLENGTH }
    else bad = 1
  }
  { s = s $0 "\n" }
  END { n = length(s); i = 1; val(""); ws(); if (bad || i <= n) exit 1; for (k = 1; k <= m; k++) print o[k] }'; }
# fetch NAME PATH: GET into $_dir/NAME (flat form)
fetch() {
  _b=$(call GET "$2") || return 22
  printf '%s\n' "$_b" | flat > "$_dir/$1" || { echo "gitlab: GET $2: unreadable JSON" >&2; return 22; }
}
# fetchall NAME PATH: every page of a list; items are numbered [page-index]. It stops at the first empty page, so neither a missing
# pagination header nor a short page hides anything.
fetchall() {
  : > "$_dir/$1"; _pg=1; case "$2" in *\?*) _q='&' ;; *) _q='?' ;; esac
  while [ $_pg -le 200 ]; do
    fetch page "$2${_q}per_page=100&page=$_pg" || return 22
    [ "$(head -1 "$_dir/page")" != "	[]" ] || return 0
    head -1 "$_dir/page" | grep -q '^\[' || { echo "gitlab: GET $2: expected a list" >&2; return 22; }
    sed "s/^\\[/[$_pg-/" "$_dir/page" >> "$_dir/$1"; _pg=$((_pg+1))
  done
  echo "gitlab: GET $2: too many pages" >&2; return 22
}
# v NAME PATH: value at PATH, empty if absent. items NAME: the [n] prefixes of a list.
v() { awk -v p="$2" 'index($0, p "\t") == 1 { print substr($0, length(p) + 2); exit }' "$_dir/$1"; }
items() { awk 'match($0, /^\[[0-9-]+\]/) { x = substr($0, 1, RLENGTH); if (!(x in seen)) { seen[x] = 1; print x } }' "$_dir/$1"; }
# rows NAME ARRAY FIELD...: one line per element of the array at path ARRAY, the named fields separated by spaces.
# Absent or null prints "-", spaces inside a value print "_", any other odd value prints "?"
rows() {
  _n=$1; _a=$2; shift 2
  awk -v p="$_a[" -v want="$*" '
    BEGIN { w = split(want, f, " ") }
    index($0, p) == 1 {
      r = substr($0, length(p) + 1); x = r; sub(/[^0-9].*/, "", x); r = substr(r, length(x) + 3)
      if (!(x in has)) { has[x] = 1; ord[++n] = x }
      k = r; sub(/\t.*/, "", k); t = r; sub(/^[^\t]*\t/, "", t); gsub(/ /, "_", t)
      if (t != "null" && t ~ /^[A-Za-z0-9._-]+$/) d[x, k] = t; else if (t != "null") d[x, k] = "?"
    }
    END { for (i = 1; i <= n; i++) { l = ""; for (j = 1; j <= w; j++) { t = d[ord[i], f[j]]; l = l (j > 1 ? " " : "") (t == "" ? "-" : t) } print l } }' "$_dir/$_n"
}

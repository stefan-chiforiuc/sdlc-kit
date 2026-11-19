# Shared helpers (sourced). Validation + authenticated API calls. POSIX sh.
die() { echo "${0##*/}: $*" >&2; exit 1; }
nl='
'
# valid VALUE REGEX: whole value must match; embedded newlines are rejected (grep alone checks per line)
valid() { case "$1" in *"$nl"*) return 1 ;; esac; printf '%s' "$1" | grep -Eq "$2"; }

api=${SDLC_API:-https://api.github.com}
case "$api" in https://*) ;; *) die "SDLC_API must be https" ;; esac

repo=${SDLC_REPO:-$(git remote get-url origin 2>/dev/null | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}
valid "$repo" '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' || die "set SDLC_REPO=owner/repo (letters, digits, . _ -)"
case "$repo" in */.|*/..|./*|../*) die "invalid SDLC_REPO" ;; esac

# Token goes to curl via a private header file, never argv (not visible in ps).
_hdr=""
cleanup_hdr() { [ -n "$_hdr" ] && rm -f "$_hdr"; }
trap cleanup_hdr EXIT
trap 'cleanup_hdr; exit 130' INT TERM HUP
need_token() {
  [ -n "$GITHUB_TOKEN" ] || die "GITHUB_TOKEN required"
  [ -n "$_hdr" ] && return 0
  _hdr=$(mktemp) || die "mktemp failed"; chmod 600 "$_hdr"
  printf 'Authorization: Bearer %s\nAccept: application/vnd.github+json\n' "$GITHUB_TOKEN" > "$_hdr"
}
call() { # method path [data]; fails (non-zero) on HTTP errors
  need_token
  if [ -n "$3" ]; then curl -fsS -X "$1" -H "@$_hdr" -d "$3" "$api$2"; else curl -fsS -X "$1" -H "@$_hdr" "$api$2"; fi
}

#!/bin/sh
# Offline test: a fake curl stands in for Trello and Bitbucket, a local bare repo for the remote.
src=$(cd "$(dirname "$0")" && pwd); w=$(mktemp -d); mkdir "$w/bin"
cat > "$w/bin/curl" <<'E'
#!/bin/sh
cat >/dev/null; echo "$*" >> "$LOG"
case "$*" in
  */lists/*) cat "$CARDS" ;;
  *api.bitbucket.org*) echo '{"links":{"html":{"href":"https://bitbucket.org/x/pr/1"}}}' ;;
  *) echo '{}' ;;
esac
E
chmod +x "$w/bin/curl"; export PATH="$w/bin:$PATH" LOG="$w/log" CARDS="$w/cards"
export TRELLO_KEY=k TRELLO_TOKEN=SECRETTOK BITBUCKET_OAUTH_TOKEN=SECRETBB BITBUCKET_REPO_FULL_NAME=w/r BITBUCKET_BUILD_NUMBER=7
export LIST_READY=ready LIST_DOING=doing LIST_REVIEW=review LIST_NEEDS_INFO=info
C=5abbe4b7ddc1b351ef961414
echo "[{\"id\":\"$C\",\"name\":\"Add \\\"x\\\" \$(touch pwned)\",\"desc\":\"do it\",\"shortUrl\":\"https://trello.com/c/a\",\"checklists\":[{\"name\":\"Acceptance\",\"checkItems\":[{\"name\":\"works\"}]}]}]" > "$CARDS"
new() { rm -f "$LOG"; d=$(mktemp -d "$w/XXXX"); git init -q --bare "$d/o"; git init -q -b trunk "$d/r"; cd "$d/r"
  cp -r "$src/.agent-ci" "$src/bitbucket-pipelines.yml" .; echo a > a.txt; git add -A; git -c user.name=t -c user.email=t@t commit -qm i; git remote add origin "$d/o"; }
diffp() { git add -A -- . ':!.agent'; git diff --cached --binary HEAD -- . ':!.agent' > .agent/change.patch; git reset -q --hard; }
ck() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fi; }

new; sh .agent-ci/take.sh; ck "take: task written with criteria" 'grep -q "\- \[ \] works" .agent/task.md'
ck "take: card moved to doing" 'grep -q "idList=doing" $LOG'
echo b > a.txt; echo n > new.txt; echo done > .agent/summary.md; diffp; sh .agent-ci/publish.sh
ck "publish: branch pushed with both files" '[ "$(git --git-dir=$d/o show --name-only --format= agent/$C | tr "\n" " ")" = "a.txt new.txt " ]'
ck "publish: PR opened, card to review" 'grep -q pullrequests $LOG && grep -q "idList=review" $LOG'
ck "card title is never executed" '[ ! -e pwned ]'
ck "secrets never on the command line" '! grep -q SECRET $LOG'

for f in bitbucket-pipelines.yml .agent-ci/publish.sh CLAUDE.md; do
  new; sh .agent-ci/take.sh; echo evil >> $f; diffp; sh .agent-ci/publish.sh >/dev/null; rc=$?
  ck "blocked: change to $f" '[ $rc = 1 ] && [ -z "$(git --git-dir=$d/o branch)" ] && ! grep -q pullrequests $LOG'
done
new; sh .agent-ci/take.sh; git mv bitbucket-pipelines.yml x.yml; diffp; sh .agent-ci/publish.sh >/dev/null; ck "blocked: rename of pipeline file" '! grep -q pullrequests $LOG'
new; sh .agent-ci/take.sh; echo "Which x?" > .agent/question.md; diffp; sh .agent-ci/publish.sh >/dev/null; rc=$?
ck "question: card to needs-info, no PR" '[ $rc = 0 ] && grep -q "Which x" $LOG && grep -q "idList=info" $LOG && ! grep -q pullrequests $LOG'
new; echo '[]' > "$CARDS"; sh .agent-ci/take.sh >/dev/null; ck "empty list: stops" "[ $? = 1 ]"

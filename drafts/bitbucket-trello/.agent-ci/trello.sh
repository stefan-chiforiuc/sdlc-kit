# Sourced. trello METHOD PATH [curl args...]; the credentials go in via stdin, not the command line.
trello() {
  m=$1; p=$2; shift 2
  printf 'header = "Authorization: OAuth oauth_consumer_key=\\"%s\\", oauth_token=\\"%s\\""\n' "$TRELLO_KEY" "$TRELLO_TOKEN" |
    curl -fsS -K - -X "$m" "$@" "https://api.trello.com/1$p"
}
comment() { trello POST "/cards/$1/actions/comments" --data-urlencode "text=$2" >/dev/null; }
move()    { trello PUT "/cards/$1" --data-urlencode "idList=$2" >/dev/null; }
build="https://bitbucket.org/$BITBUCKET_REPO_FULL_NAME/pipelines/results/$BITBUCKET_BUILD_NUMBER"

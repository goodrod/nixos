# Keeps one Discord message, the DungeonCall pact board, up to date. The WoW
# addon renders the board into DungeonCallDB.board; WoW writes its
# SavedVariables on every UI reload and logout. This waits for that file to
# change and edits the board message. Friends each run this with the same
# webhook: the message id is synced in game (DungeonCallDB.boardId), so all
# of them edit the same message. Without a shared id it posts its own board
# once and edits that.
# (WoW's chat log was tried first: it is buffered, not written as you play.)
# SAVED_VARIABLES, WEBHOOK_FILE, READER and STATE_DIRECTORY come from the unit.
hook="$(cat "$WEBHOOK_FILE")"
revFile="$STATE_DIRECTORY/board-rev"
idFile="$STATE_DIRECTORY/board-message-id"
dir="$(dirname "$SAVED_VARIABLES")"
file="$(basename "$SAVED_VARIABLES")"

send() { # method url payload -> prints "<http code> <message id>"
  local out code
  out=$(curl -sS -w '\n%{http_code}' -A dungeoncall-watch -H 'Content-Type: application/json' \
    -X "$1" -d "$3" "$2") || { echo "failed"; return; }
  code="${out##*$'\n'}"
  echo "$code $(jq -r '.id // empty' <<<"${out%$'\n'*}" 2>/dev/null)"
}

update() {
  local line rev shared text last payload result code id
  line="$(lua "$READER" "$SAVED_VARIABLES")"
  [[ -n "$line" ]] || return 0
  IFS=$'\x1f' read -r rev shared text <<<"$line"
  text="${text//$'\x1e'/$'\n'}"
  last="$(cat "$revFile" 2>/dev/null || echo 0)"
  ((rev > last)) || return 0
  payload=$(jq -n --arg c "$text" '{username: "DungeonCall", content: $c, allowed_mentions: {parse: []}}')

  result="failed"
  if [[ -n "$shared" ]]; then
    # shared board: never post a second one, even if this id is gone
    result=$(send PATCH "$hook/messages/$shared" "$payload")
    read -r code _ <<<"$result"
    if [[ "$code" != 2?? ]]; then
      echo "shared board $shared update failed ($result), will retry on the next save"
      return 0
    fi
    echo "$rev" >"$revFile"
    echo "board updated (rev $rev, shared message $shared)"
    return 0
  fi
  if [[ -s "$idFile" ]]; then
    result=$(send PATCH "$hook/messages/$(cat "$idFile")" "$payload")
    # the message was deleted in Discord: start a new one
    if [[ "$result" == 404* ]]; then rm -f "$idFile"; fi
  fi
  if [[ ! -s "$idFile" ]]; then
    result=$(send POST "$hook?wait=true" "$payload")
    read -r code id <<<"$result"
    if [[ "$code" == 2?? && -n "${id:-}" ]]; then echo "$id" >"$idFile"; fi
  fi
  read -r code _ <<<"$result"
  if [[ "$code" != 2?? ]]; then
    echo "board update failed ($result), will retry on the next save"
    return 0
  fi
  echo "$rev" >"$revFile"
  echo "board updated (rev $rev, message $(cat "$idFile"))"
}

mkdir -p "$dir"
update
inotifywait -m -q -e close_write -e moved_to --format '%f' "$dir" | while IFS= read -r changed; do
  if [[ "$changed" == "$file" ]]; then update; fi
done

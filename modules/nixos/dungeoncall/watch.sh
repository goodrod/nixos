# Keeps the DungeonCall pact board on Discord in sync with the WoW addon, both ways.
#
# Out: the addon renders the board into DungeonCallDB.board; WoW writes its
# SavedVariables on every UI reload and logout. On each change this edits the
# board message, attaching pact-state.json (plan, levels, latest event, board id).
# Friends each run this with the same webhook: the message id is synced in game
# (DungeonCallDB.boardId), so all of them edit the same message. Without a
# shared id it posts its own board once and edits that.
#
# In: while WoW is closed, every MERGE_EVERY seconds it fetches the board's
# pact-state.json and merges anything newer into the SavedVariables, so the
# addon knows what friends did while you were offline. Never while WoW runs:
# WoW loads the file at login and overwrites it on logout.
#
# (WoW's chat log was tried first for "out": it is buffered, not written as you play.)
# SAVED_VARIABLES, WEBHOOK_FILE, READER, MERGER and STATE_DIRECTORY come from the unit.
hook="$(cat "$WEBHOOK_FILE")"
revFile="$STATE_DIRECTORY/board-rev"
idFile="$STATE_DIRECTORY/board-message-id"
dir="$(dirname "$SAVED_VARIABLES")"
file="$(basename "$SAVED_VARIABLES")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
MERGE_EVERY="${MERGE_EVERY:-120}"

boardMessage() { # the message to edit/fetch: the shared one, else our own
  local shared
  shared="$(lua "$READER" "$SAVED_VARIABLES" board | cut -d $'\x1f' -f2)"
  if [[ -n "$shared" ]]; then echo "$shared"; elif [[ -s "$idFile" ]]; then cat "$idFile"; fi
}

send() { # method url -> prints "<http code> <message id>"; sends $tmp/payload.json + $tmp/pact-state.json
  local out code
  out=$(curl -sS -w '\n%{http_code}' -A dungeoncall-watch -X "$1" \
    -F "payload_json=<$tmp/payload.json;type=application/json" \
    -F "files[0]=@$tmp/pact-state.json;type=application/json;filename=pact-state.json" "$2") || { echo "failed"; return; }
  code="${out##*$'\n'}"
  echo "$code $(jq -r '.id // empty' <<<"${out%$'\n'*}" 2>/dev/null)"
}

update() {
  local line rev shared text last result code id
  line="$(lua "$READER" "$SAVED_VARIABLES" board)"
  [[ -n "$line" ]] || return 0
  IFS=$'\x1f' read -r rev shared text <<<"$line"
  text="${text//$'\x1e'/$'\n'}"
  last="$(cat "$revFile" 2>/dev/null || echo 0)"
  ((rev > last)) || return 0
  jq -n --arg c "$text" '{username: "DungeonCall", content: $c, allowed_mentions: {parse: []}, attachments: []}' >"$tmp/payload.json"
  lua "$READER" "$SAVED_VARIABLES" state >"$tmp/pact-state.json"

  result="failed"
  if [[ -n "$shared" ]]; then
    # shared board: never post a second one, even if this id is gone
    result=$(send PATCH "$hook/messages/$shared")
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
    result=$(send PATCH "$hook/messages/$(cat "$idFile")")
    # the message was deleted in Discord: start a new one
    if [[ "$result" == 404* ]]; then rm -f "$idFile"; fi
  fi
  if [[ ! -s "$idFile" ]]; then
    result=$(send POST "$hook?wait=true")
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

merge() {
  local msg url
  if pgrep -x Wow.exe >/dev/null; then return 0; fi
  msg="$(boardMessage)"
  [[ -n "$msg" ]] || return 0
  url=$(curl -sS -A dungeoncall-watch "$hook/messages/$msg" \
    | jq -r '.attachments[]? | select(.filename == "pact-state.json") | .url' 2>/dev/null | head -n1) || return 0
  [[ -n "$url" ]] || return 0
  curl -sS -A dungeoncall-watch -o "$tmp/remote.json" "$url" || return 0
  jq -r '
    def clean: tostring | gsub("[\t\r]"; " ") | gsub("\n"; "\u001e");
    "plan\t\(.plan.rev)\t\(.plan.ids | map(tostring) | join(","))",
    (.roster // {} | to_entries[] | "roster\t\(.key | clean)\t\(.value.level)\t\(.value.class | clean)\t\(.value.seen)"),
    (if .lastEvent then "event\t\(.lastEvent.at)\t\(.lastEvent.text | clean)" else empty end),
    (if .boardId then "boardid\t\(.boardId.rev)\t\(.boardId.id | clean)" else empty end)
  ' "$tmp/remote.json" >"$tmp/remote.lines" 2>/dev/null || return 0
  lua "$MERGER" "$SAVED_VARIABLES" "$tmp/remote.lines" >"$tmp/merged.lua" || return 0
  [[ -s "$tmp/merged.lua" ]] || return 0
  # re-check: WoW may have started meanwhile
  if pgrep -x Wow.exe >/dev/null; then return 0; fi
  cp "$tmp/merged.lua" "$dir/.$file.merge" && mv "$dir/.$file.merge" "$SAVED_VARIABLES"
  echo "merged friends' pact state from the board into $file"
}

mkdir -p "$dir"
update
merge
while sleep "$MERGE_EVERY"; do merge; done &
inotifywait -m -q -e close_write -e moved_to --format '%f' "$dir" | while IFS= read -r changed; do
  if [[ "$changed" == "$file" ]]; then update; fi
done

# Keeps the shared DungeonCall pact board on Discord in sync with the WoW addon.
# Several friends run this against the same message, so every write is a merge:
# the board's pact-state.json holds plan, levels, latest event and board id, each
# part carrying its own version, and merging keeps the newest of each part
# (Board.lua in the addon). Any order of merges gives the same result.
#
# Out: when the addon's SavedVariables change (WoW writes them on /reload and
# logout), fetch the board's state, merge ours in, draw the board from the merged
# state and edit the message. Then re-fetch: if another friend's script overwrote
# it in between and our data is missing, do it again (up to 5 times, random waits).
#
# Self-repair: a slow write can still land after another script already checked,
# wiping data whose owner stopped looking. So every MERGE_EVERY seconds each script
# also checks that the board holds all of its data and rewrites it if not (safe
# while WoW runs: it only touches Discord). The board converges within minutes.
#
# In: while WoW is closed, every MERGE_EVERY seconds merge the board's state into
# the SavedVariables, so the addon knows what friends did while you were offline.
# Never while WoW runs: WoW loads the file at login and overwrites it on logout.
#
# SAVED_VARIABLES, WEBHOOK_FILE, PACT (pact.lua), BOARD_LUA (the addon's Board.lua),
# BOARD_MESSAGE_ID (the group's board; without it the first script posts one) and
# STATE_DIRECTORY come from the unit.
hook="$(cat "$WEBHOOK_FILE")"
revFile="$STATE_DIRECTORY/board-rev"
idFile="$STATE_DIRECTORY/board-message-id"
dir="$(dirname "$SAVED_VARIABLES")"
file="$(basename "$SAVED_VARIABLES")"
tmp="$(mktemp -d)"
mkdir -p "$tmp/in"
trap 'rm -rf "$tmp"' EXIT
MERGE_EVERY="${MERGE_EVERY:-120}"
export BOARD_LUA

pact() { lua "$PACT" "$@"; }

boardMessage() { # the board: synced in game, else configured, else one we posted ourselves
  local shared
  shared="$(pact rev "$SAVED_VARIABLES" | cut -f2)"
  if [[ -n "$shared" ]]; then echo "$shared"
  elif [[ -n "${BOARD_MESSAGE_ID:-}" ]]; then echo "$BOARD_MESSAGE_ID"
  elif [[ -s "$idFile" ]]; then cat "$idFile"; fi
}

fetchState() { # message id, work dir -> writes <dir>/remote.json (empty state if none); returns 1 on HTTP failure
  local url
  echo '{}' >"$2/remote.json"
  [[ -n "$1" ]] || return 0
  curl -sS -f -A dungeoncall-watch -o "$2/msg.json" "$hook/messages/$1" || return 1
  url=$(jq -r '.attachments[]? | select(.filename == "pact-state.json") | .url' "$2/msg.json" | head -n1)
  [[ -n "$url" ]] || return 0
  curl -sS -f -A dungeoncall-watch -o "$2/remote.json" "$url" || return 1
}

send() { # method url -> prints "<http code> <message id>"; sends $tmp/payload.json + $tmp/merged.json
  local out code
  out=$(curl -sS -w '\n%{http_code}' -A dungeoncall-watch -X "$1" \
    -F "payload_json=<$tmp/payload.json;type=application/json" \
    -F "files[0]=@$tmp/merged.json;type=application/json;filename=pact-state.json" "$2") || { echo "failed"; return; }
  code="${out##*$'\n'}"
  echo "$code $(jq -r '.id // empty' <<<"${out%$'\n'*}" 2>/dev/null)"
}

# One update at a time (save-triggered and self-repair run in different loops).
update() { (flock 9 && update_locked "$@") 9>"$tmp/update.lock"; }

update_locked() { # optional "force": rewrite even if the addon's board did not change
  local rev shared last msg attempt result code id
  IFS=$'\t' read -r rev shared <<<"$(pact rev "$SAVED_VARIABLES")"
  # a configured board counts as shared: never post a second one
  if [[ -z "$shared" && -n "${BOARD_MESSAGE_ID:-}" ]]; then shared="$BOARD_MESSAGE_ID"; fi
  last="$(cat "$revFile" 2>/dev/null || echo 0)"
  if [[ "${1:-}" != force ]] && ! ((rev > last)); then return 0; fi
  pact state "$SAVED_VARIABLES" >"$tmp/local.json"

  for attempt in 1 2 3 4 5; do
    msg="$(boardMessage)"
    if ! fetchState "$msg" "$tmp"; then
      echo "could not read the board, will retry on the next save"
      return 0
    fi
    pact merge "$tmp/remote.json" "$tmp/local.json" >"$tmp/merged.json"
    pact render "$tmp/merged.json" "$(date +%s)" >"$tmp/text.md"
    jq -n --rawfile c "$tmp/text.md" \
      '{username: "DungeonCall", content: $c, allowed_mentions: {parse: []}, attachments: []}' >"$tmp/payload.json"

    if [[ -n "$msg" ]]; then
      result=$(send PATCH "$hook/messages/$msg")
      if [[ "$result" == 404* && -z "$shared" ]]; then rm -f "$idFile"; msg=""; fi
    fi
    if [[ -z "$msg" ]]; then
      if [[ -n "$shared" ]]; then
        echo "shared board is gone ($result), not posting a second one; will retry on the next save"
        return 0
      fi
      result=$(send POST "$hook?wait=true")
      read -r code id <<<"$result"
      if [[ "$code" == 2?? && -n "${id:-}" ]]; then echo "$id" >"$idFile"; msg="$id"; fi
    fi
    read -r code _ <<<"$result"
    if [[ "$code" != 2?? ]]; then
      echo "board update failed ($result), will retry on the next save"
      return 0
    fi

    # did a friend's script overwrite us in between? then merge again
    sleep "$((1 + RANDOM % 3))"
    if fetchState "$msg" "$tmp" && pact covers "$tmp/remote.json" "$tmp/local.json"; then
      echo "$rev" >"$revFile"
      echo "board updated (rev $rev, message $msg, attempt $attempt)"
      return 0
    fi
    echo "board changed under us (attempt $attempt), merging again"
  done
  echo "board still racing after 5 attempts, will retry on the next save"
}

repair() { # the board lost some of our data (a late write from a friend): put it back
  local msg
  msg="$(boardMessage)"
  [[ -n "$msg" ]] || return 0
  mkdir -p "$tmp/chk"
  fetchState "$msg" "$tmp/chk" || return 0
  pact state "$SAVED_VARIABLES" >"$tmp/chk/local.json"
  if ! pact covers "$tmp/chk/remote.json" "$tmp/chk/local.json"; then
    echo "board is missing some of our data, restoring it"
    update force
  fi
}

merge() {
  if pgrep -x Wow.exe >/dev/null; then return 0; fi
  # own work dir: this runs in the background next to update()
  fetchState "$(boardMessage)" "$tmp/in" || return 0
  pact into "$SAVED_VARIABLES" "$tmp/in/remote.json" >"$tmp/in/merged.lua" || return 0
  [[ -s "$tmp/in/merged.lua" ]] || return 0
  if pgrep -x Wow.exe >/dev/null; then return 0; fi # WoW may have started meanwhile
  cp "$tmp/in/merged.lua" "$dir/.$file.merge" && mv "$dir/.$file.merge" "$SAVED_VARIABLES"
  echo "merged friends' pact state from the board into $file"
}

mkdir -p "$dir"
update
merge
while sleep "$MERGE_EVERY"; do merge; repair; done &
inotifywait -m -q -e close_write -e moved_to --format '%f' "$dir" | while IFS= read -r changed; do
  if [[ "$changed" == "$file" ]]; then update; fi
done

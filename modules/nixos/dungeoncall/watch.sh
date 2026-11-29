# Posts new DungeonCall requests to a Discord webhook. The WoW addon adds each
# request to DungeonCallDB.outbox and reloads the UI, which writes its
# SavedVariables file at once; this waits for that file to change and posts
# every entry newer than the last one posted. (WoW's chat log was tried first:
# it is buffered and not written out as messages arrive.)
# SAVED_VARIABLES, WEBHOOK_FILE, READER and STATE_DIRECTORY come from the unit.
hook="$(cat "$WEBHOOK_FILE")"
state="$STATE_DIRECTORY/last-posted"
dir="$(dirname "$SAVED_VARIABLES")"
file="$(basename "$SAVED_VARIABLES")"

newest() { lua "$READER" "$SAVED_VARIABLES" 0 | cut -d $'\x1f' -f1 | sort -n | tail -n1; }

# First start: don't post whatever is already in the outbox.
if [[ ! -f "$state" ]]; then
  if [[ -f "$SAVED_VARIABLES" ]]; then newest >"$state"; fi
  [[ -s "$state" ]] || echo 0 >"$state"
fi

post_new() {
  local last id who where needs whois note msg payload code
  last="$(cat "$state")"
  while IFS=$'\x1f' read -r id who where needs whois note; do
    msg="**${who}**"
    if [[ -n "$whois" ]]; then msg+=" (level ${whois})"; fi
    msg+=" is looking for a group: **${where}**"
    if [[ -n "$needs" ]]; then msg+=" - ${needs^}"; fi
    if [[ -n "$note" ]]; then msg+=$'\n> '"${note}"; fi
    payload=$(jq -n --arg c "$msg" '{username: "DungeonCall", content: $c, allowed_mentions: {parse: []}}')
    code=$(curl -sS -o /dev/null -w '%{http_code}' -A dungeoncall-watch \
      -H 'Content-Type: application/json' -d "$payload" "$hook") || code="failed"
    if [[ "$code" != 2?? ]]; then
      echo "post failed ($code), will retry on the next save: $msg"
      return
    fi
    echo "posted: $msg"
    echo "$id" >"$state"
  done < <(lua "$READER" "$SAVED_VARIABLES" "$last" | sort -n -t $'\x1f' -k1,1)
}

mkdir -p "$dir"
post_new
inotifywait -m -q -e close_write -e moved_to --format '%f' "$dir" | while IFS= read -r changed; do
  if [[ "$changed" == "$file" ]]; then post_new; fi
done

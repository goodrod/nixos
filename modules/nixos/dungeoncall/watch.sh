# Forwards DungeonCall requests from WoW's chat log to a Discord webhook.
# The WoW addon DungeonCall posts
#   [DungeonCall] <dungeon> :: need <roles> :: <level> <class> :: <note>
# into a private channel and turns chat logging on; this tails the log and
# posts each request. LOG, WEBHOOK_FILE and CHANNEL come from the unit.
hook="$(cat "$WEBHOOK_FILE")"
last=""
lastAt=0
re='\[[0-9]+\. ([^]]+)\] ([^:]+): \[DungeonCall\] (.*)$'

tail -n0 -F "$LOG" 2>/dev/null | while IFS= read -r line; do
  line="${line%$'\r'}"
  [[ "$line" == *"[DungeonCall]"* ]] || continue
  # e.g. "11/29/2026 11:20:01.123  [5. DungeonCallW1337] Legendary-Eagle: [DungeonCall] ..."
  [[ "$line" =~ $re ]] || continue
  chan="${BASH_REMATCH[1]}"
  who="${BASH_REMATCH[2]}"
  body="${BASH_REMATCH[3]}"
  [[ "${chan,,}" == "${CHANNEL,,}" ]] || continue

  now=$(date +%s)
  key="$who|$body"
  if [[ "$key" == "$last" && $((now - lastAt)) -lt 120 ]]; then continue; fi
  last="$key"
  lastAt=$now

  where="" needs="" whois="" note=""
  IFS=$'\x1f' read -r where needs whois note <<<"${body// :: /$'\x1f'}" || true
  msg="**${who}**"
  if [[ -n "$whois" ]]; then msg+=" (level ${whois})"; fi
  msg+=" is looking for a group: **${where}**"
  if [[ -n "$needs" ]]; then msg+=" - ${needs^}"; fi
  if [[ -n "$note" ]]; then msg+=$'\n> '"${note}"; fi

  payload=$(jq -n --arg c "$msg" '{username: "DungeonCall", content: $c, allowed_mentions: {parse: []}}')
  code=$(curl -sS -o /dev/null -w '%{http_code}' -A dungeoncall-watch \
    -H 'Content-Type: application/json' -d "$payload" "$hook") || code="failed"
  echo "posted ($code): $msg"
done

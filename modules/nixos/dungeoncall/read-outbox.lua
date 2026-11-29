-- Prints DungeonCallDB.outbox entries newer than arg[2], one per line:
-- id \31 message. Newlines inside a message are sent as \30.
local ok = pcall(dofile, arg[1])
if not ok or type(DungeonCallDB) ~= "table" or type(DungeonCallDB.outbox) ~= "table" then return end
local after = tonumber(arg[2]) or 0
local function clean(v) return (tostring(v or ""):gsub("\r", ""):gsub("\n", "\30"):gsub("[%c]", function(c) return c == "\30" and c or " " end)) end
for _, e in ipairs(DungeonCallDB.outbox) do
  local id = type(e) == "table" and tonumber(e.id)
  if id and id > after then
    local msg = e.text
    if not msg then -- version 1 entries: build the message here
      msg = ("**%s**"):format(e.who or "?")
      if (e.whois or "") ~= "" then msg = msg .. (" (level %s)"):format(e.whois) end
      msg = msg .. (" is looking for a group: **%s**"):format(e.where or "?")
      if (e.needs or "") ~= "" then msg = msg .. " - " .. e.needs:gsub("^%l", string.upper) end
      if (e.note or "") ~= "" then msg = msg .. "\n> " .. e.note end
    end
    print(("%d\31%s"):format(id, clean(msg)))
  end
end

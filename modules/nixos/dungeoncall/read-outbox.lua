-- Prints DungeonCallDB.outbox entries newer than arg[2], one per line,
-- fields separated by \31: id, who, where, needs, whois, note.
local ok = pcall(dofile, arg[1])
if not ok or type(DungeonCallDB) ~= "table" or type(DungeonCallDB.outbox) ~= "table" then return end
local after = tonumber(arg[2]) or 0
local function clean(v) return (tostring(v or ""):gsub("[%c]", " ")) end
for _, e in ipairs(DungeonCallDB.outbox) do
  if type(e) == "table" and tonumber(e.id) and tonumber(e.id) > after then
    print(table.concat({ ("%d"):format(e.id), clean(e.who), clean(e.where), clean(e.needs), clean(e.whois), clean(e.note) }, "\31"))
  end
end

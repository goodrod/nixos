-- read-board.lua <SavedVariables> board : prints "rev \31 shared message id \31 text"
--   (newlines as \30), if there is a board. The shared id is synced in game.
-- read-board.lua <SavedVariables> state : prints the pact state as JSON (attached to
--   the board as pact-state.json so friends' scripts can merge it while WoW is closed).
local ok = pcall(dofile, arg[1])
local db = ok and type(DungeonCallDB) == "table" and DungeonCallDB or nil
local mode = arg[2] or "board"

if mode == "board" then
  local b = db and db.board
  if type(b) ~= "table" or not tonumber(b.rev) or type(b.text) ~= "string" then return end
  local shared = type(db.boardId) == "table" and tostring(db.boardId.id or ""):match("^%d+$") or ""
  local text = b.text:gsub("\r", ""):gsub("\n", "\30"):gsub("%c", function(c) return c == "\30" and c or " " end)
  print(("%d\31%s\31%s"):format(b.rev, shared, text))
  return
end

local function str(s)
  return '"' .. tostring(s):gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
    return ("\\u%04x"):format(c:byte())
  end) .. '"'
end
local function int(n) return ("%d"):format(tonumber(n) or 0) end
if not db then return end
local parts = { '"v":1' }
local plan = type(db.plan) == "table" and db.plan or { rev = 0, set = {} }
local ids = {}
for id, on in pairs(plan.set or {}) do if on and tonumber(id) then ids[#ids + 1] = int(id) end end
table.sort(ids, function(a, b) return tonumber(a) < tonumber(b) end)
parts[#parts + 1] = ('"plan":{"rev":%s,"ids":[%s]}'):format(int(plan.rev), table.concat(ids, ","))
local roster = {}
for name, r in pairs(type(db.roster) == "table" and db.roster or {}) do
  if type(r) == "table" then
    roster[#roster + 1] = ('%s:{"level":%s,"class":%s,"seen":%s}'):format(str(name), int(r.level), str(r.class or ""), int(r.seen))
  end
end
table.sort(roster)
parts[#parts + 1] = '"roster":{' .. table.concat(roster, ",") .. "}"
if type(db.lastEvent) == "table" and db.lastEvent.text then
  parts[#parts + 1] = ('"lastEvent":{"at":%s,"text":%s}'):format(int(db.lastEvent.at), str(db.lastEvent.text))
end
if type(db.boardId) == "table" and tostring(db.boardId.id or ""):match("^%d+$") then
  parts[#parts + 1] = ('"boardId":{"rev":%s,"id":%s}'):format(int(db.boardId.rev), str(db.boardId.id))
end
print("{" .. table.concat(parts, ",") .. "}")

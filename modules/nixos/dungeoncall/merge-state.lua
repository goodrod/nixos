-- merge-state.lua <SavedVariables> <state lines> : prints the SavedVariables file with a
-- friend's pact state merged in (newest wins), or nothing if nothing changed.
-- State lines come from pact-state.json via jq (see watch.sh), tab separated:
--   plan <rev> <id,id,...> | roster <name> <level> <class> <seen> | event <at> <text, \30 = newline> | boardid <rev> <id>
-- Only run while WoW is closed: WoW loads this file at login and overwrites it on logout.
pcall(dofile, arg[1])
local db = type(DungeonCallDB) == "table" and DungeonCallDB or {}
local changed = false

for line in io.lines(arg[2]) do
  local f = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
  local kind = f[1]
  if kind == "plan" then
    local rev = tonumber(f[2])
    db.plan = type(db.plan) == "table" and db.plan or { rev = 0, set = {}, v = 2 }
    if rev and rev > (tonumber(db.plan.rev) or 0) then
      local set = {}
      for id in (f[3] or ""):gmatch("%d+") do set[tonumber(id)] = true end
      db.plan = { rev = rev, set = set, v = 2 }
      changed = true
    end
  elseif kind == "roster" then
    local name, level, seen = f[2], tonumber(f[3]), tonumber(f[5])
    db.roster = type(db.roster) == "table" and db.roster or {}
    local cur = db.roster[name]
    if name and name ~= "" and level and seen and (type(cur) ~= "table" or seen > (tonumber(cur.seen) or 0)) then
      db.roster[name] = { level = level, class = f[4] or "", seen = seen }
      changed = true
    end
  elseif kind == "event" then
    local at, text = tonumber(f[2]), f[3]
    local cur = type(db.lastEvent) == "table" and tonumber(db.lastEvent.at) or 0
    if at and text and text ~= "" and at > cur then
      db.lastEvent = { at = at, text = (text:gsub("\30", "\n")) }
      changed = true
    end
  elseif kind == "boardid" then
    local rev, id = tonumber(f[2]), f[3]
    local cur = type(db.boardId) == "table" and tonumber(db.boardId.rev) or -1
    if rev and id and id:match("^%d+$") and rev > cur then
      db.boardId = { rev = rev, id = id }
      changed = true
    end
  end
end
if not changed then return end

-- SavedVariables syntax WoW (Lua 5.1) reads back
local function ser(v, indent)
  local t = type(v)
  if t == "string" then return ("%q"):format(v) end
  if t == "number" then return v == math.floor(v) and ("%d"):format(v) or ("%.17g"):format(v) end
  if t == "boolean" then return tostring(v) end
  if t ~= "table" then return "nil" end
  local out = { "{" }
  for k, val in pairs(v) do
    local key = type(k) == "number" and ("[%d]"):format(k) or ("[%q]"):format(tostring(k))
    out[#out + 1] = indent .. "\t" .. key .. " = " .. ser(val, indent .. "\t") .. ","
  end
  out[#out + 1] = indent .. "}"
  return table.concat(out, "\n")
end
io.write("\nDungeonCallDB = ", ser(db, ""), "\n")

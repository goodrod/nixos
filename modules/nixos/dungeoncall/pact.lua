-- pact.lua: the DungeonCall sync logic for scripts outside WoW. Needs BOARD_LUA = the
-- addon's Board.lua (dungeon list, merge rule, board drawing), shared with the addon.
--   pact.lua rev    <SavedVariables>         -> "<board rev>\t<shared board message id or empty>"
--   pact.lua state  <SavedVariables>         -> the local pact state as JSON
--   pact.lua merge  <a.json> <b.json>        -> a merged with b (newest of each part wins)
--   pact.lua covers <remote.json> <local.json> -> exit 0 if remote already holds everything in local
--   pact.lua render <state.json> <now>       -> the board message text
--   pact.lua into   <SavedVariables> <state.json> -> the file with state merged in, or nothing if unchanged
dofile(assert(os.getenv("BOARD_LUA"), "BOARD_LUA not set"))
local B = DungeonCallBoard

-- JSON (data only: the remote state is never executed)
local function decode(s)
  local i = 1
  local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
  local value
  local function utf8char(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
    return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
  end
  local function str()
    i = i + 1
    local out = {}
    while true do
      local c = s:sub(i, i)
      if c == "" then error("unterminated string") end
      if c == '"' then i = i + 1; return table.concat(out) end
      if c == "\\" then
        local e = s:sub(i + 1, i + 1)
        local map = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
        if map[e] then out[#out + 1] = map[e]; i = i + 2
        elseif e == "u" then out[#out + 1] = utf8char(tonumber(s:sub(i + 2, i + 5), 16) or error("bad \\u")); i = i + 6
        else error("bad escape") end
      else out[#out + 1] = c; i = i + 1 end
    end
  end
  function value()
    ws()
    local c = s:sub(i, i)
    if c == "{" then
      local t = {}
      i = i + 1; ws()
      if s:sub(i, i) == "}" then i = i + 1; return t end
      while true do
        ws(); if s:sub(i, i) ~= '"' then error("object key expected") end
        local k = str(); ws()
        if s:sub(i, i) ~= ":" then error("':' expected") end
        i = i + 1
        t[k] = value(); ws()
        local d = s:sub(i, i); i = i + 1
        if d == "}" then return t elseif d ~= "," then error("',' or '}' expected") end
      end
    elseif c == "[" then
      local t = {}
      i = i + 1; ws()
      if s:sub(i, i) == "]" then i = i + 1; return t end
      while true do
        t[#t + 1] = value(); ws()
        local d = s:sub(i, i); i = i + 1
        if d == "]" then return t elseif d ~= "," then error("',' or ']' expected") end
      end
    elseif c == '"' then return str()
    elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
      if not num or num == "" then error("bad value at " .. i) end
      i = i + #num
      return tonumber(num)
    end
  end
  local v = value()
  return v
end

local function enc(v)
  local t = type(v)
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c)
      if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
      return ("\\u%04x"):format(c:byte())
    end) .. '"'
  end
  if t == "number" then return v == math.floor(v) and ("%d"):format(v) or tostring(v) end
  if t == "boolean" then return tostring(v) end
  if t ~= "table" then return "null" end
  if v[1] ~= nil then
    local out = {}
    for _, x in ipairs(v) do out[#out + 1] = enc(x) end
    return "[" .. table.concat(out, ",") .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = enc(k) .. ":" .. enc(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

-- state <-> JSON shape: plan = {"items": {"<id>": {"on": bool, "at": n}}} (v2);
-- v1 JSON had plan = {"rev": n, "ids": [...]} and is still read.
local function toJson(st)
  local items = {}
  for id, it in pairs(B.planItems(st.plan)) do
    items[#items + 1] = ('"%d":{"on":%s,"at":%d}'):format(id, it.on and "true" or "false", it.at)
  end
  table.sort(items)
  local parts = { '"v":2', '"plan":{"items":{' .. table.concat(items, ",") .. "}}",
    '"roster":' .. (next(st.roster or {}) and enc(st.roster) or "{}") }
  if st.lastEvent then parts[#parts + 1] = '"lastEvent":' .. enc(st.lastEvent) end
  if st.boardId then parts[#parts + 1] = '"boardId":' .. enc(st.boardId) end
  return "{" .. table.concat(parts, ",") .. "}"
end
local function fromJson(path)
  local f = io.open(path)
  if not f then return {} end
  local ok, j = pcall(decode, f:read("*a"))
  f:close()
  if not ok or type(j) ~= "table" then return {} end
  local st = {}
  local set = {}
  if type(j.plan) == "table" then
    if type(j.plan.items) == "table" then
      B.merge(st, { plan = { v = 3, items = j.plan.items } }) -- planItems turns the string keys into numbers
    else
      for _, id in ipairs(type(j.plan.ids) == "table" and j.plan.ids or {}) do set[id] = true end
      B.merge(st, { plan = { rev = j.plan.rev, set = set } })
    end
  end
  B.merge(st, { roster = j.roster, lastEvent = j.lastEvent, boardId = j.boardId })
  return st
end
local function loadSV(path)
  DungeonCallDB = nil
  pcall(dofile, path)
  return type(DungeonCallDB) == "table" and DungeonCallDB or {}
end
local function stateOf(db)
  local st = {}
  B.merge(st, { plan = db.plan, roster = db.roster, lastEvent = db.lastEvent, boardId = db.boardId })
  return st
end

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

local cmd = arg[1]
if cmd == "rev" then
  local db = loadSV(arg[2])
  local shared = type(db.boardId) == "table" and tostring(db.boardId.id or ""):match("^%d+$") or ""
  print(("%d\t%s"):format(type(db.board) == "table" and tonumber(db.board.rev) or 0, shared))
elseif cmd == "state" then
  print(toJson(stateOf(loadSV(arg[2]))))
elseif cmd == "merge" then
  local a = fromJson(arg[2])
  B.merge(a, fromJson(arg[3]))
  print(toJson(a))
elseif cmd == "covers" then
  os.exit(B.merge(fromJson(arg[2]), fromJson(arg[3])) and 1 or 0)
elseif cmd == "render" then
  local now = tonumber(arg[3]) or os.time()
  io.write(B.render(fromJson(arg[2]), now), ("\n-# updated <t:%d:R>"):format(now))
elseif cmd == "into" then
  local db = loadSV(arg[2])
  local st = stateOf(db)
  if not B.merge(st, fromJson(arg[3])) then return end
  db.plan = { v = 3, items = B.planItems(st.plan) }
  db.roster, db.lastEvent, db.boardId = st.roster, st.lastEvent, st.boardId
  io.write("\nDungeonCallDB = ", ser(db, ""), "\n")
else
  io.stderr:write("usage: see the top of pact.lua\n")
  os.exit(2)
end

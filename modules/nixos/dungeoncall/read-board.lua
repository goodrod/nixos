-- Prints the addon's pact board as "rev \31 shared message id \31 text"
-- (newlines as \30), if any. The shared id is synced between friends in game.
local ok = pcall(dofile, arg[1])
local db = ok and type(DungeonCallDB) == "table" and DungeonCallDB
local b = db and db.board
if type(b) ~= "table" or not tonumber(b.rev) or type(b.text) ~= "string" then return end
local shared = type(db.boardId) == "table" and tostring(db.boardId.id or ""):match("^%d+$") or ""
local text = b.text:gsub("\r", ""):gsub("\n", "\30"):gsub("%c", function(c) return c == "\30" and c or " " end)
print(("%d\31%s\31%s"):format(b.rev, shared, text))

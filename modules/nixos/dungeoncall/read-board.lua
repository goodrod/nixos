-- Prints the addon's pact board as "rev \31 text" (newlines as \30), if any.
local ok = pcall(dofile, arg[1])
local b = ok and type(DungeonCallDB) == "table" and DungeonCallDB.board
if type(b) ~= "table" or not tonumber(b.rev) or type(b.text) ~= "string" then return end
local text = b.text:gsub("\r", ""):gsub("\n", "\30"):gsub("%c", function(c) return c == "\30" and c or " " end)
print(("%d\31%s"):format(b.rev, text))

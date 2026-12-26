-- The client extension as text: raceManager.lua, then each module whose `M` it
-- copies onto the extension (`D.panel = M`). So `function M.login(` is found
-- wherever it is, and a name defined in two of them is seen twice.
--
--   local client = dofile('tests/lib/client_source.lua')

local function read(path)
  local f = assert(io.open(path, 'r')); local s = f:read('*a'); f:close(); return s
end
local out = { read('lua/ge/extensions/raceManager.lua') }
for _, path in ipairs(dofile('tests/lib/modules.lua')('lua/ge/extensions/raceManager')) do
  local s = read(path)
  if s:find('\nD.panel = M\n', 1, true) then out[#out + 1] = s end
end
return table.concat(out, '\n')

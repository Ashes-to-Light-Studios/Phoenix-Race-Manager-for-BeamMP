-- PhoenixRM: the file helpers maps.lua, prlm.lua, discord.lua, update.lua and
-- hosttools.lua share. Bytes in, bytes out; nothing here starts a process, so
-- the hosted release ships it.
--
-- NOTHING GLOBAL AT FILE SCOPE: BeamMP runs every .lua in the plugin folder on
-- its own too.

local D = {}

-- A path under `root`, which is '' on a server and a scratch folder in a test.
function D.under(root, p)
  if root == '' or p:match('^%a:') or p:sub(1, 1) == '/' then return p end
  return root .. '/' .. p
end

function D.read(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end

function D.exists(path)
  local f = io.open(path, 'rb')
  if f then f:close(); return true end
  return false
end

function D.pause(seconds)
  local stop = os.clock() + seconds
  while os.clock() < stop do end
end

-- Read back every time: a full disk writes short without raising. `tries` (1)
-- is for a file a download stream may still have open, which fails for a moment.
function D.write(path, data, tries)
  tries = tries or 1
  for try = 1, tries do
    local f = io.open(path, 'wb')
    if f then
      local ok = f:write(data)
      f:close()
      if ok and D.read(path) == data then return true end
    end
    if try < tries then D.pause(0.25) end
  end
  return false
end

return D

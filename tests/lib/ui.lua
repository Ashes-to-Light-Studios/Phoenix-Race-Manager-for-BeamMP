-- A HUD app's file as the game gets it: each `@include` line replaced by the
-- part it names, as tools/deploy.py does for the client zip.
--
--   local js = dofile('tests/lib/ui.lua')('ui/modules/apps/RaceManager/app.js')

local function read(path)
  local f = assert(io.open(path, 'r'), 'cannot open ' .. path); local s = f:read('*a'); f:close(); return s
end
return function (path)
  local dir = path:match('^.*/')
  return (read(path):gsub('[^\n]*@include (%S+)[^\n]*\n', function (part) return read(dir .. part) end))
end

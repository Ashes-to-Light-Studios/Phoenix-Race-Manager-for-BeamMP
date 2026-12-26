-- Headless test for how raceManager.lua and the files beside it join up.
--
-- 1. A module defines nothing global.
-- 2. It takes the extension's functions from the table given to its init(). One
--    forgotten, or declared further down, is a nil that only fails when the
--    feature is used.
-- 3. LuaJIT, which the game runs, refuses a function that captures more than 60
--    locals, and the mod is gone with one line in the log. Lua 5.4 allows 255.
--
-- Run:  lua tests/client_modules_test.lua

local check, done = dofile('tests/lib/check.lua')('client_modules_test')
local FOLDER = 'lua/ge/extensions/raceManager'
package.path = 'lua/ge/extensions/?.lua;' .. package.path

local asked, inited, files = {}, {}, 0
for _, path in ipairs(dofile('tests/lib/modules.lua')(FOLDER)) do
  local name = path:match('([%w_]+)%.lua$')
  files = files + 1
  local before = {}
  for k in pairs(_G) do before[k] = true end
  local mod = require('raceManager/' .. name)
  local new = {}
  for k in pairs(_G) do if not before[k] then new[#new + 1] = k end end
  check(#new == 0, name .. '.lua defines nothing global (got ' .. table.concat(new, ', ') .. ')')

  local init = type(mod) == 'table' and mod.init
  if init then
    mod.init = function (h, ...)
      inited[name] = true
      if type(h) ~= 'table' then return init(h, ...) end
      setmetatable(h, { __index = function (_, key)
        asked[#asked + 1] = name .. '.init reads "' .. tostring(key) .. '"'
      end })
      local out = table.pack(init(h, ...))
      setmetatable(h, nil)
      return table.unpack(out, 1, out.n)
    end
  end
end

local car = dofile('tests/lib/client.lua')
local n = 0
for _ in pairs(inited) do n = n + 1 end
check(n > 15, 'raceManager.lua initialised the modules (' .. n .. ' of ' .. files .. ')')
check(#asked == 0, 'every module is given all that its init() reads (missing: ' .. table.concat(asked, '; ') .. ')')

-- Every function that can be reached from the extension and its handlers.
local seen, functions, most, worst = {}, 0, 0, '?'
local function walk(v)
  if (type(v) ~= 'table' and type(v) ~= 'function') or seen[v] then return end
  seen[v] = true
  if type(v) == 'table' then
    for k, x in next, v do walk(k); walk(x) end
    return
  end
  local info = debug.getinfo(v, 'uS')
  if info.what == 'C' or not info.source:find('extensions/raceManager', 1, true) then return end
  functions = functions + 1
  if info.nups > most then most, worst = info.nups, info.short_src .. ':' .. info.linedefined end
  for i = 1, info.nups do local _, up = debug.getupvalue(v, i); walk(up) end
end
walk(car.RM); walk(car.handlers); walk(package.loaded)
check(functions > 1000, 'the functions were found (' .. functions .. ')')
check(most <= 60, 'none captures more than 60 locals (' .. most .. ' at ' .. worst .. ')')

done()

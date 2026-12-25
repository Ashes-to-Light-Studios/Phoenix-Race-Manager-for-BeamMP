-- Headless test for how main.lua and the files beside it join up.
--
-- 1. BeamMP runs every .lua in the folder on its own. One whose name sorts after
--    main.lua runs after it, so a global it defined would replace a live one.
-- 2. A module takes main.lua's functions from the table given to its init(). One
--    that main.lua forgot, or had not defined yet, is a nil that only fails when
--    the feature is used.
--
-- Run:  lua tests/modules_test.lua

local check, done = dofile('tests/lib/check.lua')('modules_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin' })

local FOLDER, MAIN = 'server/RaceManager', 'server/RaceManager/main.lua'
package.path = FOLDER .. '/?.lua;' .. package.path

-- These two define their handlers at file scope. They sort before main.lua, so
-- the copy it initialises comes last and wins.
local AT_FILE_SCOPE = { derby = true, drag = true }

local asked, inited = {}, 0
for _, path in ipairs(dofile('tests/lib/modules.lua')(FOLDER)) do
  local name = path:match('([%w_]+)%.lua$')
  if path ~= MAIN then
    local before = {}
    for k in pairs(_G) do before[k] = true end
    dofile(path)
    local new = {}
    for k in pairs(_G) do
      if not before[k] then new[#new + 1] = k; _G[k] = nil end
    end
    check(AT_FILE_SCOPE[name] or #new == 0,
      name .. '.lua run on its own defines nothing global (got ' .. table.concat(new, ', ') .. ')')

    local mod = require(name)
    local init = type(mod) == 'table' and mod.init
    if init then
      mod.init = function (h, ...)
        inited = inited + 1
        setmetatable(h, { __index = function (_, key)
          asked[#asked + 1] = name .. '.init reads "' .. tostring(key) .. '"'
        end })
        local out = table.pack(init(h, ...))
        setmetatable(h, nil)
        return table.unpack(out, 1, out.n)
      end
    end
  end
end

S.boot()
check(inited > 10, 'main.lua initialised the modules (' .. inited .. ')')
check(#asked == 0, 'every module is given all that its init() reads (missing: '
  .. table.concat(asked, '; ') .. ')')

done()

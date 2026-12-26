-- A fake BeamMP for a test of the server plugin, and a clean data folder.
--
--   local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Bob' })
--   S.boot()                      -- main.lua loaded and onInit run
--   RM_onPlayerJoin(0)
--   S.last('RM_Update', 0)        -- the last payload of that event sent to 0
--
-- A payload is the plugin's own table: JsonEncode hands it through. S.connected
-- may change as players come and go. A test that needs more of MP adds it.

local json = dofile('tests/lib/json.lua')
local S = { sent = {}, chat = {}, DATA = 'Resources/Server/PhoenixRM Server/Data' }

function S.last(event, target)
  for i = #S.sent, 1, -1 do
    local e = S.sent[i]
    if e.event == event and (target == nil or e.target == target) then return e.payload end
  end
end

function S.read(name)
  local f = io.open(S.DATA .. '/' .. name, 'r')
  if not f then return nil end
  local text = f:read('*a')
  f:close()
  return text
end

function S.write(name, text)
  local f = assert(io.open(S.DATA .. '/' .. name, 'w'))
  f:write(text)
  f:close()
end

-- A file in Data/ as a table, or nil.
function S.data(name)
  local text = S.read(name)
  return text and json(text)
end

function S.boot()
  dofile('server/RaceManager/main.lua')
  onInit()
end

return function (connected)
  S.connected = connected
  if package.config:sub(1, 1) == '\\' then
    os.execute('rmdir /s /q Resources 2>nul')
  else
    os.execute('rm -rf Resources')
  end
  MP = {
    GetPlayerName = function (pid) return S.connected[pid] end,
    GetPlayers = function ()
      local t = {}
      for pid, name in pairs(S.connected) do t[pid] = name end
      return t
    end,
    SendChatMessage = function (to, msg) S.chat[#S.chat + 1] = { to = to, msg = msg } end,
    TriggerClientEvent = function (target, event, payload)
      S.sent[#S.sent + 1] = { target = target, event = event, payload = payload }
    end,
    RegisterEvent = function () end,
    CreateEventTimer = function () end,
    CancelEventTimer = function () end,
    RemoveVehicle = function () end,
    Settings = { Map = 0 },
    Get = function () return '/levels/gridmap_v2/info.json' end,
  }
  Util = { JsonEncode = function (t) return t end, JsonDecode = json }
  return S
end

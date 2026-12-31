-- PhoenixRM: WEB POSTS SENT BY THE SERVER ITSELF, on a server that can (PhoenixMP's
-- MP.WebSend). discord.lua and prlm.lua use it there instead of starting a program;
-- on BeamMP M.on() is false and this file does nothing.
--
-- The server's owner lists the sites it may reach, in its own settings: an admin here
-- can set a webhook, not open a site.

local M = {}

function M.on() return type(MP) == 'table' and type(MP.WebSend) == 'function' end

-- true, or nil and why.
function M.allowed(url) return MP.WebAllowed(url) end

function M.ask(why)
  return 'This server may not post there yet: ' .. tostring(why)
    .. '. Its owner adds the site there and restarts it.'
end

-- One request at a time for each `who`. `done` gets a code, the HTTP status and the
-- answer: code 0 for a request that was answered, else why it was not, in words.
local waiting = {}
function M.send(who, url, request, done)
  local event = 'RM_Web' .. who
  if waiting[event] == nil then
    _G[event] = function (status, body)
      local last = waiting[event]
      waiting[event] = false
      if not last then return end
      if tonumber(status) == 0 then return last(tostring(body or 'no answer')) end
      last(0, tostring(status), body)
    end
    MP.RegisterEvent(event, event)
  end
  waiting[event] = done
  local ok, why = MP.WebSend(event, url, request)
  if not ok then waiting[event] = false end
  return ok, why
end

return M

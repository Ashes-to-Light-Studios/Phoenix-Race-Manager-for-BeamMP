-- Server copy of driver learning. Bound to the bot connection and one grid.
-- Only a timed lap opens a short window for a single update.
local M = {}
local host, profiles, dirty, retry = nil, {}, false, 0
local MAX = 256
local function file() return host.DATA_DIR .. '/bot-learning-v1.json' end

local function key(k)
  return type(k) == 'string' and #k <= 48 and k:match('^%d+%-%d+%-%d+%-%d+$')
end

-- Same tuple format as raceManager/experience.lua. Make a fresh array so
-- unrelated JSON fields never reach storage or another client.
local function clean(a)
  if type(a) ~= 'table' or #a < 2 or #a > 162 or (#a - 2) % 4 ~= 0 then return end
  local out = {}
  for i = 1, #a do
    local x = a[i]
    if type(x) ~= 'number' or x ~= x or math.abs(x) > 100000 then return end
    out[i] = x
  end
  if a[1] < 0.1 or a[1] > 2 or a[2] < 0.02 or a[2] > 0.5 then return end
  for i = 3, #a, 4 do
    if a[i+2] < 0.55 or a[i+2] > 1 or (a[i+3] ~= 0 and a[i+3] ~= 1) then return end
  end
  return out
end

function M.load(h)
  host, profiles, dirty, retry = h, {}, false, 0
  local f = io.open(file(), 'r')
  if not f then return end
  local raw = f:read(2097153)
  f:close()
  if not raw or #raw > 2097152 then return end
  local ok, data = pcall(Util.JsonDecode, raw)
  if not ok or type(data) ~= 'table' then return end
  for _, e in ipairs(data) do
    if type(e) == 'table' and key(e.key) and type(e.name) == 'string' and #e.name <= 64 then
      local values = clean(e.values)
      if values then profiles[#profiles+1] = { name = e.name, key = e.key, values = values } end
      if #profiles == MAX then break end
    end
  end
end

-- Coalesce the field's laps into at most one write per bot timer tick.
function M.flush()
  if not dirty or os.time() < retry then return end
  host.ensureDir()
  if host.writeFile(file(), host.jsonStringify(profiles)) then dirty = false
  else
    retry = os.time() + 30
    print('[PhoenixRM] Could not save AI learning. Retrying in 30 seconds.')
  end
end

-- At most one vote per driver. A newcomer inherits conservative estimates
-- from the most recent matching field, never a single driver's mistakes.
local function median(list)
  table.sort(list)
  local n = #list
  return (list[math.floor((n+1)/2)] + list[math.floor((n+2)/2)]) * 0.5
end

local function knowledge(name, k)
  local seen, grip, gain, field = {}, {}, {}, {}
  for _, e in ipairs(profiles) do
    if e.key == k then
      if e.name == name then return e.values, false end
      if not seen[e.name] and #field < 15 then
        seen[e.name] = true
        field[#field+1] = e.values
        grip[#grip+1], gain[#gain+1] = e.values[1], e.values[2]
      end
    end
  end
  if #field < 3 then return end
  local g, steer = median(grip), median(gain)
  local votes, spots = 0, {}
  for _, a in ipairs(field) do
    if math.abs(a[1]-g) <= g*0.2 and math.abs(a[2]-steer) <= steer*0.25 then
      votes = votes + 1
      for i = 3, #a, 4 do
        local x, y = a[i], a[i+1]
        local cell = math.floor(x/20) .. ',' .. math.floor(y/20)
        local s = spots[cell] or { x = x, y = y, count = 0, sum = 0 }
        if s.last ~= a and (s.x-x)^2 + (s.y-y)^2 <= 15^2 then
          s.last, s.count, s.sum = a, s.count + 1, s.sum + a[i+2]
        end
        spots[cell] = s
      end
    end
  end
  if votes < 3 then return end
  local out, keys = { g, steer }, {}
  for id, s in pairs(spots) do
    if s.count > votes/2 then keys[#keys+1] = id end
  end
  table.sort(keys)
  for i = 1, math.min(40, #keys) do
    local s = spots[keys[i]]
    out[#out+1], out[#out+2] = s.x, s.y
    out[#out+1], out[#out+2] = math.max(0.95, s.sum/s.count), 0
  end
  return out, true
end

function M.receive(pid, b, raw)
  if not b or b.leaving or type(raw) ~= 'string' or #raw > 4096 then return end
  local ok, d = pcall(Util.JsonDecode, raw)
  if not ok or type(d) ~= 'table' then return end
  local now = os.time()
  if d.values == nil then
    if b.lookup == now or not key(d.key) or type(d.token) ~= 'number' or
        not (d.token >= 1 and d.token <= 2147483647 and d.token % 1 == 0) then return end
    if host.race.phase ~= 'grid' and host.race.phase ~= 'countdown' and host.race.phase ~= 'qualifying' then return end
    b.lookup, b.memory, b.token, b.credit = now, d.key, d.token, nil
    local values, pooled = knowledge(b.name, d.key)
    if values then
      MP.TriggerClientEvent(pid, 'RM_BotMemory', Util.JsonEncode({ token = d.token, values = values, pooled = pooled }))
    end
    return
  end
  if not b.credit or now > b.credit or not b.memory or d.token ~= b.token then return end
  local values = clean(d.values)
  if not values then return end
  b.credit = nil
  for i = #profiles, 1, -1 do
    local e = profiles[i]
    if e.name == b.name and e.key == b.memory then table.remove(profiles, i) end
  end
  table.insert(profiles, 1, { name = b.name, key = b.memory, values = values })
  profiles[MAX + 1], dirty = nil, true
end

return M

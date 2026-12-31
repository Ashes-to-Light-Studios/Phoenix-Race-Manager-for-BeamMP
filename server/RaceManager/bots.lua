-- PhoenixRM: AI DRIVERS. The server half: how many, who they are, what they drive,
-- and whose PC runs them. Each joins as a player of its own, so the grid, the timing,
-- the results and the cup treat it as one more driver. The driving is the client's
-- (raceManager/bots.lua).
--
-- ONLY ON A PHOENIXMP SERVER: MP.AddBot and MP.GetBotDriver. BeamMP has neither, and
-- there M.can is false and nothing here runs.
--
-- ADDED AND TAKEN OUT BETWEEN SESSIONS ONLY. A driver who left mid-race is a DNF.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_Bots* handlers come from init().

local M = {}
local host, race

M.MAX = 15
M.TICK_MS = 1500
M.JOIN_WITHIN = 12       -- seconds from being asked for to being here
M.MAX_SPEC = 32000       -- a car, encoded
M.can = false
M.problem = nil          -- why there are fewer than asked for, for the panel

local NAMES = {
  'Alder', 'Bexley', 'Calloway', 'Draven', 'Ellison', 'Farrow', 'Granger', 'Hollis', 'Ivers', 'Jessup',
  'Kessler', 'Lomax', 'Mercer', 'Nyland', 'Osgood', 'Pruitt', 'Quillan', 'Radley', 'Sorrel', 'Tackett',
  'Upshaw', 'Vance', 'Wexler', 'Yarrow', 'Zeller', 'Barlow', 'Corbin', 'Dunmore', 'Everly', 'Fenwick',
}

local set = {
  count = 0,       -- AI drivers wanted
  fill = false,    -- count is the whole field, and AI drivers make up what people leave
  low = 60, high = 90,   -- skill, percent: the field is spread between them
  nerve = 50,      -- how close they race, percent
  cars = 'mine',   -- 'mine' (the car the admin was in) or 'garage' (the Garage List, in turn)
  spec = nil,      -- that car: { model, setup }
  label = nil,     -- what it is called
  road = 11,       -- meters: the widest road they may use
  share = false,   -- run them on everybody's PC, not one
  names = nil,     -- the league's own names, or nil
}
local crew = {}        -- [pid] = { name, skill, nerve, car, by }
local asked = {}       -- [name] = the same, not here yet, and `at`
local owner = nil      -- the player who set them up: theirs is the PC that runs them
local warmed = false

local function now() return os.time() end
local function size(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function runnerOf(pid)
  if not M.can then return nil end
  local ok, by = pcall(MP.GetBotDriver, pid)
  return ok and by or nil
end
function M.is(pid) return runnerOf(tonumber(pid)) ~= nil end

local function people()
  local list = {}
  for pid in pairs(host.onlinePlayers()) do
    if not M.is(pid) then list[#list + 1] = pid end
  end
  table.sort(list)
  return list
end

-- ---------------------------------------------------------------------------
-- Data/bots.json
-- ---------------------------------------------------------------------------
local function file() return host.DATA_DIR .. '/bots.json' end

local function whole(v, lo, hi, other)
  v = tonumber(v)
  if not v or v ~= v then return other end
  return math.floor(math.max(lo, math.min(v, hi)) + 0.5)
end

local function cleanSpec(raw)
  if type(raw) ~= 'table' or type(raw.model) ~= 'string' or not raw.model:find('^[%w_%-]+$') or #raw.model > 64 then return nil end
  local spec = { model = raw.model, setup = type(raw.setup) == 'table' and raw.setup or nil }
  local ok, text = pcall(host.jsonStringify, spec)
  if not ok or #tostring(text) > M.MAX_SPEC then return nil end
  return spec
end

local function cleanNames(raw)
  if type(raw) ~= 'table' then return nil end
  local out, seen = {}, {}
  for _, n in ipairs(raw) do
    n = type(n) == 'string' and n:gsub('%c', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '') or ''
    if n ~= '' and #n <= 28 and not seen[n:lower()] and #out < 40 and (not utf8 or utf8.len(n)) then
      seen[n:lower()], out[#out + 1] = true, n
    end
  end
  return #out > 0 and out or nil
end

local function take(raw)
  set.count = whole(raw.count, 0, M.MAX, set.count)
  if raw.fill ~= nil then set.fill = raw.fill == true end
  set.low = whole(raw.low, 0, 100, set.low)
  set.high = whole(raw.high, 0, 100, set.high)
  if set.high < set.low then set.low, set.high = set.high, set.low end
  set.nerve = whole(raw.nerve, 0, 100, set.nerve)
  if raw.cars == 'mine' or raw.cars == 'garage' then set.cars = raw.cars end
  set.road = whole(raw.road, 5, 40, set.road)
  if raw.share ~= nil then set.share = raw.share == true end
  if raw.names ~= nil then set.names = cleanNames(raw.names) end
  if raw.spec ~= nil then
    local spec = cleanSpec(raw.spec)
    if spec then
      set.spec = spec
      set.label = type(raw.label) == 'string' and raw.label:gsub('%c', ''):sub(1, 60) or spec.model
    end
  end
end

local function save()
  if not warmed then return end
  if host.ensureDir then host.ensureDir() end
  local t = { version = 1 }
  for k, v in pairs(set) do t[k] = v end
  local ok, err = host.writeFile(file(), host.jsonStringify(t))
  if not ok then print('[PhoenixRM] AI drivers: could not write ' .. file() .. ': ' .. tostring(err)) end
end

-- ---------------------------------------------------------------------------
-- Who drives what
-- ---------------------------------------------------------------------------
local function carFor(i)
  if set.cars == 'garage' then
    local list = {}
    for _, e in ipairs(host.garage() or {}) do
      local spec = type(e.cfg) == 'table' and cleanSpec({ model = e.model, setup = { parts = e.cfg.parts, vars = e.cfg.vars } })
      if spec then list[#list + 1] = spec end
    end
    if #list > 0 then return list[(i - 1) % #list + 1] end
  end
  return set.spec
end

-- The i-th of n, spread over the skills asked for, in no order anybody can see.
local function skillFor(i, n)
  local f = n > 1 and ((i * 7) % n) / (n - 1) or 0.5
  return (set.low + (set.high - set.low) * math.min(f, 1)) / 100
end

local function freeName()
  local used = {}
  for _, name in pairs(host.onlinePlayers()) do used[tostring(name):lower()] = true end
  for name in pairs(asked) do used[name:lower()] = true end
  for _, n in ipairs(set.names or {}) do
    if not used[n:lower()] then return n end
  end
  for _, n in ipairs(NAMES) do
    if not used[('ai ' .. n):lower()] then return 'AI ' .. n end
  end
end

-- Whose PC. One PC for them all unless told to share: they leave with it.
local function runner()
  local list = people()
  if #list == 0 then return nil end
  local load = {}
  for _, b in pairs(crew) do load[b.by] = (load[b.by] or 0) + 1 end
  for _, b in pairs(asked) do load[b.by] = (load[b.by] or 0) + 1 end
  if not set.share then
    for _, pid in ipairs(list) do if pid == owner then return pid end end
    for _, pid in ipairs(list) do if host.isAuthed(pid) then return pid end end
    return list[1]
  end
  local best
  for _, pid in ipairs(list) do
    if not best or (load[pid] or 0) < (load[best] or 0) then best = pid end
  end
  return best
end

local function brief(pid)
  local b = crew[pid]
  MP.TriggerClientEvent(pid, 'RM_BotSet', Util.JsonEncode({ name = b.name, skill = b.skill, nerve = b.nerve, car = b.car }))
end

local function wanted()
  if set.count <= 0 then return 0 end
  if set.fill then return math.max(0, math.min(set.count - #people(), M.MAX)) end
  return set.count
end

function M.sync()
  if not M.can or not host.idle() then return end
  for name, b in pairs(asked) do
    if now() - b.at > M.JOIN_WITHIN then
      asked[name] = nil
      M.problem = 'The server has no room for more AI drivers, or it refused them.'
    end
  end
  local want, have = wanted(), size(crew) + size(asked)
  -- Something went wrong: those here stay, and nobody new until Apply is pressed.
  if M.problem then want = math.min(want, have) end
  if have > want then
    -- The last to come goes first.
    local list = {}
    for pid in pairs(crew) do list[#list + 1] = pid end
    table.sort(list, function (a, b) return a > b end)
    for i = 1, math.min(have - want, #list) do
      pcall(MP.DropPlayer, list[i], 'Not needed any more')
    end
  end
  for i = have + 1, want do
    local by, name = runner(), freeName()
    if not by or not name then break end
    local car = carFor(i)
    if not car then
      M.problem = set.cars == 'garage' and 'The Garage List has no car with its parts saved.'
        or 'Get in the car they should drive, then press Apply.'
      break
    end
    asked[name] = { name = name, skill = skillFor(i, want), nerve = set.nerve / 100, car = car, by = by, at = now() }
    MP.AddBot(name, by)
  end
  M.tellAdmins()
end

-- One is here: RM_onPlayerJoin, with its record made.
function M.joined(rec)
  if not M.is(rec.id) then return end
  local b = asked[rec.name] or { name = rec.name, skill = skillFor(size(crew) + 1, math.max(set.count, 1)),
    nerve = set.nerve / 100, car = carFor(size(crew) + 1) }
  asked[rec.name] = nil
  b.by = runnerOf(rec.id)
  crew[rec.id] = b
  brief(rec.id)
  print(string.format('[PhoenixRM] AI driver %s joined, run by %s (skill %d%%)', b.name,
    tostring(MP.GetPlayerName(b.by) or b.by), math.floor(b.skill * 100 + 0.5)))
  M.tellAdmins()
end

function M.left(pid)
  if not crew[pid] then return end
  crew[pid] = nil
  M.tellAdmins()
end

-- On every RM_Update, so small. nil on a server without them.
function M.wire()
  if not M.can then return nil end
  -- What they have to go by: a lap with its speed, a lap, or the checkpoints alone.
  local l = host.race.layout
  local lap = l and (l.pace and 'pace' or l.outline and 'line' or 'none') or nil
  return { n = size(crew), road = set.road, lap = lap }
end

function M.snapshot()
  local list = {}
  for pid, b in pairs(crew) do
    list[#list + 1] = { pid = pid, name = b.name, skill = math.floor(b.skill * 100 + 0.5), by = MP.GetPlayerName(b.by) }
  end
  table.sort(list, function (a, b) return a.pid < b.pid end)
  return { can = M.can, count = set.count, fill = set.fill, low = set.low, high = set.high, nerve = set.nerve,
    cars = set.cars, car = set.spec and (set.label or set.spec.model) or nil, road = set.road, share = set.share,
    names = set.names, max = M.MAX, drivers = list, coming = size(asked), problem = M.problem }
end

function M.tellAdmins()
  local text = Util.JsonEncode(M.snapshot())
  for _, pid in ipairs(people()) do
    if host.isAuthed(pid) then MP.TriggerClientEvent(pid, 'RM_Bots', text) end
  end
end

-- Apply, from the panel or the console.
function M.apply(pid, data)
  if not M.can then return false, 'AI drivers need a PhoenixMP server.' end
  take(data)
  owner, M.problem = pid, nil
  save()
  -- Those here already drive as they are told now, from the next session if one runs.
  local i = 0
  for id, b in pairs(crew) do
    i = i + 1
    b.skill, b.nerve = skillFor(i, math.max(set.count, 1)), set.nerve / 100
    -- Another car means another entry: they go, and new ones come.
    if data.spec ~= nil or data.cars ~= nil then
      local car = carFor(i)
      if car and host.idle() and host.jsonStringify(car) ~= host.jsonStringify(b.car) then
        pcall(MP.DropPlayer, id, 'Changing cars')
      end
    end
    brief(id)
  end
  M.sync()
  host.broadcast()
  return true
end

function M.set(pid, raw)
  local data = host.adminPayload(pid, raw)
  if not data then return end
  local ok, why = M.apply(pid, data)
  if not ok then MP.SendChatMessage(pid, '[PhoenixRM] ' .. why) end
end

function M.request(pid)
  if not host.isAuthed(pid) then return end
  MP.TriggerClientEvent(pid, 'RM_Bots', Util.JsonEncode(M.snapshot()))
end

-- Its car could not be made on the PC that runs it. Only it may say so.
function M.failed(pid, raw)
  if not crew[pid] then return end
  local ok, d = pcall(Util.JsonDecode, raw)
  local why = ok and type(d) == 'table' and type(d.why) == 'string' and d.why:gsub('%c', ' '):sub(1, 160) or 'no reason given'
  M.problem = 'A car could not be made for them: ' .. why
  print('[PhoenixRM] AI drivers: ' .. M.problem)
  pcall(MP.DropPlayer, pid, 'No car')
  M.tellAdmins()
end

function M.warm()
  M.can = type(MP.AddBot) == 'function' and type(MP.GetBotDriver) == 'function'
  if not M.can then return end
  local f = io.open(file(), 'r')
  if f then
    local text = f:read('*a')
    f:close()
    local ok, data = pcall(host.jsonParse, text)
    if ok and type(data) == 'table' then take(data)
    else print('[PhoenixRM] Data/bots.json does not parse, so AI drivers start from their defaults') end
  end
  warmed = true
  MP.CreateEventTimer('RM_BotsTick', M.TICK_MS)
end

function M.init(h)
  host, race = h, h.race
  function RM_onBotsSet(pid, raw) M.set(pid, raw) end
  function RM_onBotsRequest(pid) M.request(pid) end
  function RM_onBotFailed(pid, raw) M.failed(pid, raw) end
  function RM_BotsTick() M.sync() end
end

return M

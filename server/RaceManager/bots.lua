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
  style = 'classic', surface = 'dry',
  learning = false, -- keep experience on this server across changes of host
  auto = false,    -- weight shares by measured simulation speed
  share = false,   -- run them on everybody's PC, not one
  names = nil,     -- the league's own names, or nil
}
local crew = {}        -- [pid] = { name, skill, nerve, car, by }
local asked = {}       -- [name] = the same, not here yet, and `at`
local owner = nil      -- the player who set them up: theirs is the PC that runs them
local warmed = false
local moving = {}      -- keep names by grid slot while the old PC releases them
local checkCars = false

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

local labels = { 'aggressive', 'patient', 'defensive', 'technical', 'opportunistic', 'rookie' }
local styles = { classic=true, mixed=true }
for _, label in ipairs(labels) do styles[label] = true end
local function personality(name, style)
  if style == 'mixed' then
    local h = 0
    for i = 1, #name do h = (h * 131 + name:byte(i)) % 65521 end
    return labels[1 + h % #labels]
  end
  return style
end


local surfaces = { dry=true, wet=true, loose=true, snow=true }
local function take(raw)
  if styles[raw.style] then set.style = raw.style end
  if surfaces[raw.surface] then set.surface = raw.surface end
  set.count = whole(raw.count, 0, M.MAX, set.count)
  if raw.fill ~= nil then set.fill = raw.fill == true end
  set.low = whole(raw.low, 0, 100, set.low)
  set.high = whole(raw.high, 0, 100, set.high)
  if set.high < set.low then set.low, set.high = set.high, set.low end
  set.nerve = whole(raw.nerve, 0, 100, set.nerve)
  if raw.cars == 'mine' or raw.cars == 'garage' then set.cars = raw.cars end
  set.road = whole(raw.road, 5, 40, set.road)
  if raw.share ~= nil then set.share = raw.share == true end
  if raw.learning ~= nil then set.learning = raw.learning == true and host.memory ~= nil end
  if raw.auto ~= nil then set.auto = raw.auto == true end
  if not set.share then set.auto = false end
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

-- Walk every rank exactly once, including fields of 7 and 14.
local function skillFor(i, n)
  local step = n % 7 == 0 and 5 or 7
  local f = n > 1 and ((i * step) % n) / (n - 1) or 0.5
  return (set.low + (set.high - set.low) * f) / 100
end

local function freeName(slot)
  local used = {}
  for _, name in pairs(host.onlinePlayers()) do used[tostring(name):lower()] = true end
  for name in pairs(asked) do used[name:lower()] = true end
  local name = moving[slot]
  if name and not used[name:lower()] then return name end
  for _, n in pairs(moving) do used[n:lower()] = true end
  for _, n in ipairs(set.names or {}) do
    if not used[n:lower()] then return n end
  end
  for _, n in ipairs(NAMES) do
    if not used[('ai ' .. n):lower()] then return 'AI ' .. n end
  end
end

-- Whose PC. One PC for them all unless told to share: they leave with it.
local function singleHost(list)
  if #list == 0 then return nil end
  for _, pid in ipairs(list) do if pid == owner then return pid end end
  for _, pid in ipairs(list) do if host.isAuthed(pid) then return pid end end
  return list[1]
end

-- Only the connection sending a sample can change its own weight. Never
-- infer administrative rights or any race result from performance reports.
local samples, lastMove, transfer = {}, -math.huge, nil
local function current(pid)
  local s = samples[pid]
  if s and now() - s.at <= 10 then return s end
end

function M.performance(pid, raw)
  if not set.auto or type(raw) ~= 'string' or #raw > 384 or M.is(pid) then return end
  local prev = current(pid)
  if prev and prev.at == now() then return end
  local ok, d = pcall(Util.JsonDecode, raw)
  if not ok or type(d) ~= 'table' or not host.onlinePlayers()[pid] then return end
  local s = { at = now(), n = math.min(3, (prev and prev.n or 0) + 1) }
  for k, cap in pairs({ fps = 1000, pace = 1500, gpu = 100, p99 = 5000, active = 256, bots = M.MAX, ping = 60000 }) do
    local x = d[k]
    if k == 'ping' and x == nil then x = 0 end
    if type(x) ~= 'number' or x ~= x or x < 0 or x > cap then return end
    s[k] = math.floor(x)
  end
  if s.pace < 50 or s.fps == 0 or s.bots > s.active then return end
  -- Spawning several cars stalls frames. Discard the first interval at
  -- each bot count, including the one in which the last car spawned.
  if not prev or prev.bots ~= s.bots then
    s.n, s.weight = 0, 1
    samples[pid] = s
    return
  end
  -- A GPU-limited frame says little about spare physics capacity.
  local weight = math.min(1, (s.pace / 970) ^ 2)
  if s.gpu < 30 then weight = weight * math.min(1, s.fps / 50, 45 / math.max(1, s.p99)) end
  if s.ping > 180 then weight = weight * 0.8 end
  s.weight = math.max(0.1, weight)
  if prev.n > 0 then s.weight = 0.7 * prev.weight + 0.3 * s.weight end
  samples[pid] = s
end

local function quotas(list, want, slots)
  local room, weights, existing = {}, {}, {}
  for i = 1, want do
    local b = slots[i]
    if b then existing[b.by] = (existing[b.by] or 0) + 1 end
  end
  for _, id in ipairs(list) do
    room[id] = 0
    local s = set.auto and current(id)
    weights[id] = s and s.n >= 3 and s.bots == (existing[id] or 0) and s.weight or 1
  end
  -- Award each next seat to the least loaded PC relative to its weight.
  for i = 1, want do
    local best, cost = nil, math.huge
    for _, id in ipairs(list) do
      local nextCost = (room[id] + 0.5) / weights[id]
      if nextCost < cost then best, cost = id, nextCost end
    end
    room[best] = room[best] + 1
  end
  if set.auto then
    local changes, here = 0, 0
    for _, id in ipairs(list) do
      local count = existing[id] or 0
      here = here + count
      changes = changes + math.max(room[id] - count, 0)
    end
    -- Ignore a one-seat fluctuation. Allow the new load to settle.
    if here == want and (changes <= 1 or now() - lastMove < 20) then
      for _, id in ipairs(list) do room[id] = existing[id] or 0 end
    end
  end
  return room
end

-- Keep existing drivers on their PCs up to each PC's share. Only the
-- surplus must leave and rejoin when somebody connects between races.
local function assignments(list, want, slots)
  local plan = {}
  if #list == 0 or want == 0 then return plan end
  if not set.share then
    local pc = singleHost(list)
    for i = 1, want do plan[i] = pc end
    return plan
  end
  local room = quotas(list, want, slots)
  for i = 1, want do
    local pc = slots[i] and slots[i].by
    if (room[pc] or 0) > 0 then
      plan[i], room[pc] = pc, room[pc] - 1
    end
  end
  local j = 1
  for i = 1, want do
    if not plan[i] then
      while room[list[j]] == 0 do j = j % #list + 1 end
      local pc = list[j]
      plan[i], room[pc] = pc, room[pc] - 1
      j = j % #list + 1
    end
  end
  return plan
end

local function slots()
  local used = {}
  for _, b in pairs(asked) do used[b.slot] = b end
  for _, b in pairs(crew) do used[b.slot] = b end
  return used
end

local function brief(pid)
  local b = crew[pid]
  b.personality = personality(b.name, set.style)
  MP.TriggerClientEvent(pid, 'RM_BotSet', Util.JsonEncode({ name = b.name, skill = b.skill,
    nerve = b.nerve, car = b.car, personality = b.personality }))
end

local function wanted(list)
  if set.count <= 0 then return 0 end
  if set.fill then return math.max(0, math.min(set.count - #list, M.MAX)) end
  return set.count
end

function M.timed(pid)
  local b = crew[pid]
  if not set.learning or not b or not b.memory or b.leaving then return end
  b.credit = now() + 5
  MP.TriggerClientEvent(pid, 'RM_BotRecord', Util.JsonEncode({ token = b.token }))
end

function M.sync()
  if host.memory then
    local ok, err = pcall(host.memory.flush)
    if not ok then print('[PhoenixRM] AI learning save failed: ' .. tostring(err)) end
  end
  if not M.can then return end
  if not host.idle() then
    if set.auto then M.tellAdmins() end
    return
  end
  for name, b in pairs(asked) do
    if now() - b.at > M.JOIN_WITHIN then
      asked[name] = nil
      M.problem = 'The server has no room for more AI drivers, or it refused them.'
    end
  end
  -- Both drops and joins complete by callback. Never reuse a live name.
  local list = people()
  local want, occupied, drop = wanted(list), slots(), {}
  -- A move takes two callbacks. Recomputing weights after dropping a car
  -- can immediately send it back to the PC that just gave it up.
  local roster = table.concat(list, ',')
  local plan
  if transfer and transfer.roster == roster and transfer.want == want and next(moving) then
    plan = transfer.plan
  else
    transfer = nil
    plan = assignments(list, want, occupied)
  end
  for pid, b in pairs(crew) do
    local i = b.slot
    local by = plan[i]
    local replace = not M.problem and by and by ~= b.by
    if checkCars and i <= want then
      local car = carFor(i)
      replace = replace or (car and host.jsonStringify(car) ~= host.jsonStringify(b.car))
    end
    if i > want or replace then
      if i <= want then moving[i] = b.name end
      if not b.leaving then
        b.leaving = true
        drop[#drop + 1] = pid
      end
    elseif not b.leaving then
      local skill = skillFor(i, want)
      if b.skill ~= skill or b.nerve ~= set.nerve / 100 or b.personality ~= personality(b.name, set.style) then
        b.skill, b.nerve = skill, set.nerve / 100
        brief(pid)
      end
    end
  end
  checkCars = next(asked) ~= nil and checkCars
  for i in pairs(moving) do if i > want then moving[i] = nil end end
  if #drop > 0 then
    lastMove = now()
    if set.auto then transfer = { roster = roster, want = want, plan = plan } end
  end
  for _, pid in ipairs(drop) do
    local ok = pcall(MP.DropPlayer, pid, 'Changing the AI field')
    if not ok and crew[pid] then crew[pid].leaving = nil end
  end
  for i = 1, want do
    if M.problem then break end
    if not occupied[i] then
      local by, name = plan[i], freeName(i)
      if not by or not name then break end
      local car = carFor(i)
      if not car then
        M.problem = set.cars == 'garage' and 'The Garage List has no car with its parts saved.'
          or 'Get in the car they should drive, then press Apply.'
        break
      end
      moving[i] = nil
      asked[name] = { name = name, slot = i, skill = skillFor(i, want), nerve = set.nerve / 100, car = car, by = by, at = now() }
      MP.AddBot(name, by)
    end
  end
  M.tellAdmins()
end

-- One is here: RM_onPlayerJoin, with its record made.
function M.joined(rec)
  if not M.is(rec.id) then return end
  local b = asked[rec.name]
  if not b then
    -- Late callback or a plugin reload. Existing slots need not be consecutive.
    local used, i = slots(), 1
    while used[i] do i = i + 1 end
    b = { name = rec.name, slot = i, skill = skillFor(i, math.max(set.count, 1)),
      nerve = set.nerve / 100, car = carFor(i) }
  end
  asked[rec.name] = nil
  b.by = runnerOf(rec.id)
  crew[rec.id] = b
  brief(rec.id)
  print(string.format('[PhoenixRM] AI driver %s joined, run by %s (skill %d%%)', b.name,
    tostring(MP.GetPlayerName(b.by) or b.by), math.floor(b.skill * 100 + 0.5)))
  M.tellAdmins()
end

function M.left(pid)
  samples[pid] = nil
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
  return { n = size(crew), road = set.road, lap = lap, auto = set.auto, learning = set.learning, style = set.style, surface = set.surface }
end

function M.snapshot()
  local list = {}
  for pid, b in pairs(crew) do
    list[#list + 1] = { pid = pid, name = b.name, personality = b.personality, skill = math.floor(b.skill * 100 + 0.5), by = MP.GetPlayerName(b.by) }
  end
  table.sort(list, function (a, b) return a.pid < b.pid end)
  local hosts = {}
  if set.auto then
    for _, id in ipairs(people()) do
      local t = current(id)
      if t then
        hosts[#hosts + 1] = { name = MP.GetPlayerName(id), fps = t.fps, pace = t.pace,
          p99 = t.p99, active = t.active, bots = t.bots, ping = t.ping, gpu = t.gpu }
      end
    end
  end
  return { can = M.can, style = set.style, surface = set.surface, learning = set.learning, auto = set.auto, hosts = hosts, count = set.count, fill = set.fill, low = set.low, high = set.high, nerve = set.nerve,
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
  if not host.idle() and ((data.learning ~= nil and data.learning ~= set.learning)
      or (data.style and data.style ~= set.style) or (data.surface and data.surface ~= set.surface)) then
    return false, 'Change AI learning or racecraft between sessions.'
  end
  local auto, learning, surface = set.auto, set.learning, set.surface
  transfer = nil
  take(data)
  if learning ~= set.learning or surface ~= set.surface then
    for _, b in pairs(crew) do b.memory, b.token, b.credit, b.lookup = nil, nil, nil, nil end
  end
  if auto ~= set.auto then samples, lastMove = {}, -math.huge end
  owner, M.problem = pid, nil
  save()
  checkCars = checkCars or data.spec ~= nil or data.cars ~= nil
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
  if host.memory then host.memory.load(host) end
  warmed = true
  MP.CreateEventTimer('RM_BotsTick', M.TICK_MS)
end

function M.init(h)
  host, race = h, h.race
  function RM_onBotsSet(pid, raw) M.set(pid, raw) end
  function RM_onBotsRequest(pid) M.request(pid) end
  function RM_onBotMemory(pid, raw)
    if set.learning and crew[pid] and runnerOf(pid) == crew[pid].by then
      host.memory.receive(pid, crew[pid], raw)
    end
  end
  function RM_onBotLoad(pid, raw) M.performance(pid, raw) end
  function RM_onBotFailed(pid, raw) M.failed(pid, raw) end
  function RM_BotsTick() M.sync() end
end

return M
